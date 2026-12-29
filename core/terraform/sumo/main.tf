
terraform {
  required_version = ">= 1.5.7"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.100.0"
    }
    # Credentials come from SUMOLOGIC_ENVIRONMENT / _ACCESSID / _ACCESSKEY
    sumologic = {
        source = "SumoLogic/sumologic"
        version = ">= 3.5.1"
    }

    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

provider "sumologic" {
  #environment = var.sumo_deployment
}

data "aws_caller_identity" "current" {}


#==========================================================================================================================================
# Create one hosted collector, plus an IAM role Sumo Logic assumes to read the CloudTrail bucket.
# Role-based auth avoids storing AWS keys in Terraform state (the provider warns that key-based credentials are saved in plain text).
# The external ID is <deployment>:<orgId>.
#==========================================================================================================================================

resource "sumologic_collector" "aws" {
  name = "${var.name_prefix}-aws"
  description = "AWS CloudTrail and GuardDuty (managed by Terraform)"
  fields = {
    cloud = "aws"
  }
}

data "aws_iam_policy_document" "sumo_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.sumo_aws_account}:root"]
    }

    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = ["${var.sumo_deployment}:${var.sumo_org_id}"]
    }
  }
}

resource "aws_iam_role" "sumo_access" {
  name               = "${var.name_prefix}-sumologic-access"
  assume_role_policy = data.aws_iam_policy_document.sumo_trust.json
}

# Read-only access to the CloudTrail bucket (and KMS key, if the bucket is encrypted)
data "aws_iam_policy_document" "sumo_read" {
  statement {
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:ListBucketVersions", "s3:ListBucket"]
    resources = [aws_s3_bucket.cloudtrail.arn, "${aws_s3_bucket.cloudtrail.arn}/*"]
  }
}

resource "aws_iam_role_policy" "sumo_read" {
  name   = "sumo-read-cloudtrail"
  role   = aws_iam_role.sumo_access.id
  policy = data.aws_iam_policy_document.sumo_read.json
}

#==========================================================================================================================================
# Create the trail, its bucket and an SNS topic, then the Sumo CloudTrail source.
# Skip the AWS blocks if a trail and bucket already exist: reference them with data sources instead and keep only the SNS notification and Sumo source.
#==========================================================================================================================================
resource "aws_s3_bucket" "cloudtrail" {
  bucket        = "${var.name_prefix}-cloudtrail-${data.aws_caller_identity.current.account_id}"
  force_destroy = false
}

resource "aws_s3_bucket_public_access_block" "cloudtrail" {
  bucket                  = aws_s3_bucket.cloudtrail.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "aws_iam_policy_document" "cloudtrail_bucket" {
  statement {
    sid       = "AWSCloudTrailAclCheck"
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.cloudtrail.arn]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
  }
  statement {
    sid       = "AWSCloudTrailWrite"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.cloudtrail.arn}/AWSLogs/${data.aws_caller_identity.current.account_id}/*"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
  }
}

resource "aws_s3_bucket_policy" "cloudtrail" {
  bucket = aws_s3_bucket.cloudtrail.id
  policy = data.aws_iam_policy_document.cloudtrail_bucket.json
}

resource "aws_cloudtrail" "main" {
  name                          = "${var.name_prefix}-trail"
  s3_bucket_name                = aws_s3_bucket.cloudtrail.id
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true
  depends_on                    = [aws_s3_bucket_policy.cloudtrail]
}

#==========================================================================================================================================
# Next, the Sumo source and the SNS topic that notifies it of new log files.
# The source exports its HTTPS endpoint as url, which the SNS subscription targets; Sumo confirms the subscription automatically.
# Without the SNS subscription the source still works by polling at scan_interval; the subscription cuts latency from minutes to seconds.
#==========================================================================================================================================
resource "sumologic_cloudtrail_source" "main" {
  name          = "CloudTrail"
  description   = "AWS CloudTrail via S3 + SNS"
  category      = var.cloudtrail_category
  content_type  = "AwsCloudTrailBucket"
  scan_interval = 300000      # 5-minute scan; SNS delivers new files sooner
  paused        = false
  collector_id  = sumologic_collector.aws.id

  authentication {
    type     = "AWSRoleBasedAuthentication"
    role_arn = aws_iam_role.sumo_access.arn
  }

  path {
    type            = "S3BucketPathExpression"
    bucket_name     = aws_s3_bucket.cloudtrail.id
    path_expression = "AWSLogs/${data.aws_caller_identity.current.account_id}/CloudTrail/*"
  }
}

resource "aws_sns_topic" "cloudtrail" {
  name = "${var.name_prefix}-cloudtrail-notify"
}

data "aws_iam_policy_document" "sns_from_s3" {
  statement {
    actions   = ["SNS:Publish"]
    resources = [aws_sns_topic.cloudtrail.arn]
    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = [aws_s3_bucket.cloudtrail.arn]
    }
  }
}

resource "aws_sns_topic_policy" "cloudtrail" {
  arn    = aws_sns_topic.cloudtrail.arn
  policy = data.aws_iam_policy_document.sns_from_s3.json
}

resource "aws_s3_bucket_notification" "cloudtrail" {
  bucket = aws_s3_bucket.cloudtrail.id
  topic {
    topic_arn     = aws_sns_topic.cloudtrail.arn
    events        = ["s3:ObjectCreated:*"]
    filter_prefix = "AWSLogs/"
  }
  depends_on = [aws_sns_topic_policy.cloudtrail]
}

resource "aws_sns_topic_subscription" "sumo_cloudtrail" {
  topic_arn              = aws_sns_topic.cloudtrail.arn
  protocol               = "https"
  endpoint               = sumologic_cloudtrail_source.main.url
  endpoint_auto_confirms = true
}


#==========================================================================================================================================
# Sumo Logic's preferred GuardDuty method is EventBridge sending findings straight to an HTTP source through an API destination,
# with no Lambda to run (Sumo GuardDuty app). Findings are small JSON events, so no S3 export is needed.
#==========================================================================================================================================
resource "aws_guardduty_detector" "main" {
  enable = true
}

resource "sumologic_http_source" "guardduty" {
  name         = "GuardDuty"
  description  = "GuardDuty findings via EventBridge"
  category     = var.guardduty_category
  collector_id = sumologic_collector.aws.id
  message_per_request = false

  # Use each finding's updatedAt as the message time
  default_date_formats {
    format  = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
    locator = "\"updatedAt\"\\s*:\\s*\"([^\"]+)\""
  }
}

resource "aws_cloudwatch_event_connection" "sumo" {
  name               = "${var.name_prefix}-sumo-connection"
  authorization_type = "BASIC"
  auth_parameters {
    basic {
      username = "sumo"          # Sumo ignores these; AWS requires a value
      password = "unused"
    }
  }
}

resource "aws_cloudwatch_event_api_destination" "sumo" {
  name                             = "${var.name_prefix}-sumo-guardduty"
  connection_arn                   = aws_cloudwatch_event_connection.sumo.arn
  invocation_endpoint              = sumologic_http_source.guardduty.url
  http_method                      = "POST"
  invocation_rate_limit_per_second = 300
}

resource "aws_cloudwatch_event_rule" "guardduty" {
  name = "${var.name_prefix}-guardduty-findings"
  event_pattern = jsonencode({
    source        = ["aws.guardduty"]
    "detail-type" = ["GuardDuty Finding"]
  })
}

data "aws_iam_policy_document" "events_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "events_invoke" {
  name               = "${var.name_prefix}-events-invoke-sumo"
  assume_role_policy = data.aws_iam_policy_document.events_trust.json
}

resource "aws_iam_role_policy" "events_invoke" {
  role = aws_iam_role.events_invoke.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "events:InvokeApiDestination"
      Resource = aws_cloudwatch_event_api_destination.sumo.arn
    }]
  })
}

resource "aws_cloudwatch_event_target" "guardduty_to_sumo" {
  rule      = aws_cloudwatch_event_rule.guardduty.name
  arn       = aws_cloudwatch_event_api_destination.sumo.arn
  role_arn  = aws_iam_role.events_invoke.arn

  # Send only the finding, matching the format Sumo's GuardDuty app parses
  input_path = "$.detail"
}

data "aws_eks_cluster" "main" {
  name = var.eks_cluster_name
}

data "aws_eks_cluster_auth" "main" {
  name = var.eks_cluster_name
}

provider "helm" {
  kubernetes = {   # helm provider 3.x syntax; 2.x uses a kubernetes { } block
    host                   = data.aws_eks_cluster.main.endpoint
    cluster_ca_certificate = base64decode(data.aws_eks_cluster.main.certificate_authority[0].data)
    token                  = data.aws_eks_cluster_auth.main.token
  }
}

resource "helm_release" "sumologic" {
  name             = "sumologic"
  repository       = "https://sumologic.github.io/sumologic-kubernetes-collection"
  chart            = "sumologic"
  version          = "6.7.0"   # pin the current
  namespace        = "sumologic"
  create_namespace = true

  values = [yamlencode({
    sumologic = {
      clusterName = "${var.name_prefix}-eks"
      endpoint    = "https://api.us2.sumologic.com/api/"
      sourcelessModeAck = true
      metrics     = { 
        enabled = false # logs only, to start
        collector = {
          otelcol = {
            singleLayerPipeline = {
              migrationDocAcknowledged = true
            }
          }
        }
      }
    }
  })]

  set_sensitive = [
    { name = "sumologic.accessId",  value = var.sumo_access_id },
    { name = "sumologic.accessKey", value = var.sumo_access_key },
  ]
}
