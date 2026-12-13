/** @type {import('next').NextConfig} */
const nextConfig = {
  // No ESLint config in this repo: don't let a missing linter block the deploy.
  eslint: { ignoreDuringBuilds: true },
};

export default nextConfig;
