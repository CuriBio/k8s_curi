variable "aws_region" {
  description = "Region of the ALB (REGIONAL Web ACL lives here). CONFIGURE."
  type        = string
  default     = "us-east-2"
}
 variable "environment" {
  description = "CuriBio environment"
  type        = string
  default     = "modl"
}

variable "name_prefix" {
  description = "sumologic log name preifx"
  type        = string
}

variable "sumo_deployment" {
  description = "Sumo deployment code"
  type        = string
  default     = "us2"
}

variable "sumo_org_id" {
  description = "Sumo logic orgranization ID"
  type        = string
  default     = "00000000009D07F7"
}

variable "sumo_aws_account" {
  description = "Sumo Logic AWS account that assumes the role (confirm in Sumo docs for your deployment)"
  type        = string
  default     = "926226587429"
}

variable "cloudtrail_category" {
  description = "Cloud trail category"
  type        = string
}

variable "guardduty_category" {
  description = "Guard Duty category"
  type        = string
}

variable "eks_cluster_name" {
  description = "Cluster name"
  type        = string
}

variable "sumo_access_id" {
  type      = string
  sensitive = true
}

variable "sumo_access_key" {
  type      = string
  sensitive = true
}
