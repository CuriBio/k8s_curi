/** @type {import('next').NextConfig} */
const nextConfig = {
  output: "export",
  reactStrictMode: true,
  images: { unoptimized: true },
  compiler: { styledComponents: true },
  async redirects() {
    return [{ source: "/", destination: "/login", permanent: true }];
  },
};
module.exports = nextConfig;
