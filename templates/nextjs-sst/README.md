# Next.js + SST + OpenNext Template

A production-ready template for deploying Next.js applications to AWS using SST (Serverless Stack) and OpenNext.

## Architecture

This template uses:
- **Next.js 15+** - React framework with App Router
- **SST 3.x** - Infrastructure as Code for AWS
- **OpenNext** - Converts Next.js to AWS-compatible format (used automatically by SST)
- **AWS Lambda** - Serverless compute for server-side rendering
- **CloudFront** - Global CDN for static assets and caching
- **S3** - Static asset storage

## Prerequisites

1. **Nix with flakes enabled** (you're already using this!)
2. **AWS Account** with credentials configured
3. **Node 20+** (provided by the Nix shell)

## Quick Start

### 1. Enter the SST development shell

```bash
nix develop .#sst
```

This provides:
- Node.js 20 LTS
- pnpm (via Corepack)
- AWS CLI v2
- All necessary build tools

### 2. Install dependencies

```bash
# Install root dependencies (SST, OpenNext)
pnpm install

# Install app dependencies
cd app
pnpm install
cd ..
```

### 3. Configure AWS

```bash
# Option 1: AWS SSO (recommended)
aws configure sso
aws sso login

# Option 2: Static credentials
aws configure
```

### 4. Configure your app

Edit `sst.config.ts`:
- Change `name` to your app name
- Set your AWS `region`
- Configure domain (optional)
- Add environment variables

### 5. Develop locally

```bash
# Start Next.js dev server with SST multiplexer
pnpm sst:dev

# Or just Next.js dev server
pnpm dev
```

### 6. Deploy to AWS

```bash
# Deploy to staging
pnpm sst:deploy:staging

# Deploy to production
pnpm sst:deploy
```

## Project Structure

```
.
├── app/                    # Your Next.js application
│   ├── app/               # Next.js App Router (pages, layouts, etc.)
│   ├── public/            # Static assets
│   ├── package.json       # App dependencies
│   ├── next.config.ts     # Next.js configuration
│   └── tsconfig.json      # TypeScript config
├── sst.config.ts          # SST infrastructure config
├── open-next.config.ts    # Optional OpenNext overrides
├── package.json           # Root dependencies (SST, OpenNext)
└── .env.example           # Environment variables template
```

## Configuration

### SST Configuration (`sst.config.ts`)

The main infrastructure configuration file. Key settings:

```typescript
new sst.aws.Nextjs("WebApp", {
  path: "app",                    // Path to your Next.js app
  domain: { /* ... */ },          // Custom domain (optional)
  environment: { /* ... */ },     // Environment variables
  server: {                       // Lambda configuration
    memory: "1024 MB",
    timeout: "30 seconds",
  },
});
```

### OpenNext Configuration (`open-next.config.ts`)

Optional overrides for OpenNext behavior. Common use cases:
- Force ARM64 architecture (better performance/cost)
- Pin sharp version for image optimization
- Custom Lambda wrapper settings

### Next.js Configuration (`app/next.config.ts`)

Standard Next.js configuration. Important settings:
- `output: "standalone"` - Required for Lambda deployment
- `basePath` - If using SST Router
- `images` - Image optimization settings

## Environment Variables

### Server-side only

Regular environment variables are only available server-side:

```typescript
// .env or SST environment
DATABASE_URL=...
API_SECRET_KEY=...
```

### Client-side (browser)

Variables prefixed with `NEXT_PUBLIC_` are exposed to the browser:

```typescript
// Available in browser code
NEXT_PUBLIC_APP_NAME="My App"
NEXT_PUBLIC_API_URL="https://api.example.com"
```

Configure in `sst.config.ts`:

```typescript
environment: {
  NEXT_PUBLIC_APP_NAME: "My App",
  DATABASE_URL: process.env.DATABASE_URL,
}
```

## Adding Resources

### S3 Bucket

```typescript
const bucket = new sst.aws.Bucket("Uploads");
new sst.aws.Nextjs("WebApp", {
  path: "app",
  link: [bucket],
});
```

### Database (RDS)

```typescript
const database = new sst.aws.Postgres("Database", {
  vpc: { /* ... */ }
});
web.link([database]);
```

### Other AWS Resources

SST provides components for most AWS services. See [SST documentation](https://sst.dev/docs).

## Deployment Stages

SST supports multiple deployment stages:

```bash
# Deploy to different stages
sst deploy --stage dev
sst deploy --stage staging
sst deploy --stage prod

# Remove a stage
sst remove --stage dev
```

Each stage is isolated with separate resources.

## Custom Domains

To use a custom domain:

1. Have a Route 53 hosted zone
2. Configure in `sst.config.ts`:

```typescript
domain: {
  name: "example.com",
  redirects: ["www.example.com"],
}
```

SST will automatically:
- Create ACM certificate
- Configure CloudFront
- Set up DNS records

## Monitoring

### CloudWatch Logs

SST automatically configures CloudWatch Logs for all Lambda functions:

```bash
# View logs for a specific function
sst logs --stage prod --function WebApp/Server

# Tail logs
sst logs --stage prod --tail
```

### AWS Console

View your resources:
```bash
sst console --stage prod
```

## Troubleshooting

### Build Fails

1. Check Node version: `node --version` (should be 20+)
2. Clear caches: `rm -rf .sst app/.next node_modules`
3. Reinstall: `pnpm install`

### Deployment Fails

1. Check AWS credentials: `aws sts get-caller-identity`
2. Check region: `aws configure get region`
3. Check IAM permissions (need CloudFormation, Lambda, S3, CloudFront, etc.)

### Lambda Timeout

Increase timeout in `sst.config.ts`:

```typescript
server: {
  timeout: "60 seconds",
}
```

### Image Optimization Issues

If image optimization fails, check `open-next.config.ts`:
- Ensure sharp is installed with correct version
- Try x86_64 architecture if arm64 fails

## Integration with WikiGen Infrastructure

This template can be integrated with your existing Terranix infrastructure:

1. Reference existing VPC, KMS keys, S3 buckets
2. Use SOPS for secrets management
3. Deploy alongside other services (builder, matrix, etc.)

See `docs/guides/infrastructure/nextjs-deployment.md` for integration patterns.

## Learn More

- [SST Documentation](https://sst.dev/docs)
- [OpenNext Documentation](https://opennext.js.org/)
- [Next.js Documentation](https://nextjs.org/docs)
- [AWS Lambda](https://aws.amazon.com/lambda/)
- [CloudFront](https://aws.amazon.com/cloudfront/)

## License

This template is part of the WikiGen Nix Configuration.
