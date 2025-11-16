# Next.js Deployment with SST and OpenNext

Complete guide to deploying Next.js applications on AWS using SST (Serverless Stack) and OpenNext, integrated with the WikiGen Nix infrastructure.

---

## Overview

This guide shows you how to deploy production-ready Next.js applications to AWS with a Vercel-like experience, but fully defined in Nix and integrated with your existing infrastructure.

### What You Get

- **Serverless Architecture**: Lambda for server-side rendering, CloudFront for CDN
- **Global Performance**: Sub-100ms response times worldwide via CloudFront edge locations
- **Cost-Effective**: Pay per request, no idle servers
- **Reproducible**: Everything defined in Nix
- **Integrated**: Uses your existing VPC, KMS keys, and secrets management
- **Developer Experience**: Hot reload, instant deployments, preview environments

### Architecture Stack

```
┌─────────────────────────────────────────────────────┐
│                   CloudFront CDN                     │
│         (Global edge locations + caching)            │
└──────────────┬────────────────────────┬──────────────┘
               │                        │
         ┌─────▼─────┐            ┌────▼──────┐
         │ S3 Bucket │            │  Lambda   │
         │  (Static) │            │  (SSR)    │
         └───────────┘            └───────────┘
                                        │
                                  ┌─────▼──────┐
                                  │  AWS RDS   │
                                  │ (Optional) │
                                  └────────────┘
```

**Components:**
- **CloudFront** - Global CDN, caches static assets and API responses
- **S3** - Stores static assets (JS, CSS, images, fonts)
- **Lambda@Edge** - Handles server-side rendering and API routes
- **OpenNext** - Converts Next.js to Lambda-compatible format
- **SST** - Infrastructure as Code, provisions all AWS resources

---

## Quick Start

### Prerequisites

1. AWS account with credentials configured
2. Nix with flakes enabled (you already have this)
3. Basic familiarity with Next.js

### 1. Enter SST Development Shell

```bash
cd /Users/wikigen/Config
nix develop .#sst
```

This provides:
- Node.js 20 LTS
- pnpm (via Corepack)
- AWS CLI v2
- All necessary build tools

### 2. Create New Project from Template

```bash
# Copy template to your projects directory
cp -r templates/nextjs-sst ~/Projects/my-nextjs-app
cd ~/Projects/my-nextjs-app

# Install dependencies
pnpm install
cd app && pnpm install && cd ..
```

### 3. Configure AWS Credentials

```bash
# Option 1: AWS SSO (recommended)
aws configure sso
aws sso login

# Option 2: Static credentials
aws configure
```

### 4. Configure Your App

Edit `sst.config.ts`:

```typescript
export default $config({
  app(input) {
    return {
      name: "my-app",  // Change this to your app name
      removal: input?.stage === "production" ? "retain" : "remove",
      home: "aws",
      providers: {
        aws: {
          region: "us-west-2",  // Change to your preferred region
        },
      },
    };
  },
  // ...
});
```

### 5. Deploy

```bash
# Deploy to staging
pnpm sst:deploy:staging

# Deploy to production
pnpm sst:deploy
```

That's it! Your Next.js app is now live on AWS.

---

## Development Workflow

### Local Development

```bash
# Start SST dev mode (Next.js dev + SST multiplexer)
pnpm sst:dev

# Or just Next.js dev server
cd app && pnpm dev
```

**SST Dev Mode Benefits:**
- Links to live AWS resources (S3, databases, etc.)
- Hot reload for both frontend and infrastructure
- Console with real-time logs and metrics

### Making Changes

1. Edit your Next.js app in `app/`
2. Changes are hot-reloaded instantly
3. When ready, deploy: `pnpm sst:deploy`

### Preview Environments

Create ephemeral preview environments for PRs:

```bash
# Deploy PR #42 as a separate stage
pnpm sst deploy --stage pr-42

# Remove when PR is merged
pnpm sst remove --stage pr-42
```

Each stage is completely isolated with separate resources.

---

## Configuration

### SST Configuration (`sst.config.ts`)

Main infrastructure configuration file.

#### Basic Configuration

```typescript
export default $config({
  app(input) {
    return {
      name: "my-app",
      removal: input?.stage === "production" ? "retain" : "remove",
      home: "aws",
      providers: {
        aws: { region: "us-west-2" },
      },
    };
  },
  async run() {
    const web = new sst.aws.Nextjs("WebApp", {
      path: "app",
      environment: {
        NEXT_PUBLIC_APP_NAME: "My App",
      },
    });

    return { url: web.url };
  },
});
```

#### With Custom Domain

```typescript
const web = new sst.aws.Nextjs("WebApp", {
  path: "app",
  domain: {
    name: "example.com",
    redirects: ["www.example.com"],
    // dns: sst.cloudflare.dns(),  // Use Cloudflare DNS
  },
});
```

**Requirements:**
- Route 53 hosted zone (or Cloudflare)
- Domain registered and accessible

SST will automatically:
- Create ACM certificate
- Validate certificate via DNS
- Configure CloudFront
- Set up DNS records

#### With Database

```typescript
// Create a PostgreSQL database
const database = new sst.aws.Postgres("Database", {
  vpc: {
    // Use existing VPC from your Terranix foundation
    // Or let SST create one
  },
});

// Link to Next.js app
const web = new sst.aws.Nextjs("WebApp", {
  path: "app",
  link: [database],
  environment: {
    DATABASE_URL: database.url,
  },
});
```

#### With S3 Bucket

```typescript
// Create an S3 bucket for user uploads
const uploads = new sst.aws.Bucket("Uploads", {
  cors: true,
});

// Link to Next.js app
const web = new sst.aws.Nextjs("WebApp", {
  path: "app",
  link: [uploads],
});
```

Access in Next.js:

```typescript
import { Resource } from "sst";

// Server-side only
export async function uploadFile(file: File) {
  const s3 = new S3Client();
  await s3.send(new PutObjectCommand({
    Bucket: Resource.Uploads.name,
    Key: file.name,
    Body: file,
  }));
}
```

#### Lambda Configuration

```typescript
const web = new sst.aws.Nextjs("WebApp", {
  path: "app",
  server: {
    memory: "2048 MB",       // Increase memory for faster cold starts
    timeout: "30 seconds",    // Increase for slow API routes
    runtime: "nodejs20.x",    // Node.js runtime
    architecture: "arm64",    // Use ARM64 (Graviton) for cost savings
  },
});
```

**Recommendations:**
- **Memory**: 1024 MB minimum, 2048 MB for complex apps
- **Timeout**: 10-30 seconds (CloudFront has 30s limit)
- **Architecture**: ARM64 (Graviton2) is 20% cheaper and often faster

### OpenNext Configuration (`open-next.config.ts`)

Optional overrides for OpenNext behavior.

#### Force ARM64 with Sharp

```typescript
import type { OpenNextConfig } from "@opennextjs/aws/types/open-next";

const config: OpenNextConfig = {
  default: {
    install: {
      packages: ["sharp@0.33.5"],
      arch: "arm64",
    },
  },
  imageOptimization: {
    install: {
      packages: ["sharp@0.33.5"],
      arch: "arm64",
    },
  },
};

export default config;
```

**Why This Matters:**
- `sharp` is required for Next.js image optimization
- ARM64 is cheaper and faster than x86_64
- Pinning version ensures consistent builds

#### Custom Lambda Wrapper

```typescript
const config: OpenNextConfig = {
  default: {
    override: {
      wrapper: "aws-lambda-streaming",  // Enable streaming responses
    },
  },
};
```

### Next.js Configuration (`app/next.config.ts`)

Standard Next.js configuration with AWS-specific settings.

```typescript
import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  reactStrictMode: true,
  output: "standalone",  // Required for Lambda

  images: {
    formats: ["image/avif", "image/webp"],
    deviceSizes: [640, 750, 828, 1080, 1200, 1920, 2048, 3840],
  },

  // Optional: If using SST Router
  // basePath: "/app",
};

export default nextConfig;
```

**Important:**
- `output: "standalone"` - Required for Lambda deployment
- `basePath` - Use if mounting under a path with SST Router

---

## Environment Variables

### Server-Side Variables

Regular environment variables are only available server-side:

```bash
# .env.local (not committed to git)
DATABASE_URL=postgresql://...
API_SECRET_KEY=secret123
STRIPE_SECRET_KEY=sk_test_...
```

Configure in SST:

```typescript
environment: {
  DATABASE_URL: process.env.DATABASE_URL,
  API_SECRET_KEY: process.env.API_SECRET_KEY,
}
```

### Client-Side Variables

Variables prefixed with `NEXT_PUBLIC_` are exposed to the browser:

```bash
NEXT_PUBLIC_APP_NAME="My App"
NEXT_PUBLIC_API_URL="https://api.example.com"
```

**⚠️ Warning:** Never put secrets in `NEXT_PUBLIC_*` variables!

### SOPS Integration

For production secrets, use SOPS with Ledger:

```yaml
# nix/secrets/nextjs-prod.yaml
nextjs:
  database_url: postgresql://...
  stripe_secret: sk_live_...
  jwt_secret: ...
```

Encrypt:

```bash
export GNUPGHOME=~/.gnupg-ledger
sops -e -i nix/secrets/nextjs-prod.yaml
```

Access in Lambda:

```typescript
// Set up sops-nix to mount secrets to /run/secrets/
const databaseUrl = fs.readFileSync("/run/secrets/database-url", "utf8");
```

---

## Deployment Stages

SST supports multiple isolated deployment stages:

```bash
# Development
pnpm sst deploy --stage dev

# Staging
pnpm sst deploy --stage staging

# Production
pnpm sst deploy --stage prod
```

Each stage has:
- Separate AWS resources (Lambda, S3, CloudFront)
- Separate environment variables
- Separate domain (optional)
- Isolated state

### Stage-Specific Configuration

```typescript
export default $config({
  app(input) {
    const isProd = input?.stage === "production";

    return {
      name: "my-app",
      removal: isProd ? "retain" : "remove",
    };
  },
  async run() {
    const web = new sst.aws.Nextjs("WebApp", {
      path: "app",
      domain: $app.stage === "production"
        ? { name: "example.com" }
        : undefined,
      server: {
        memory: $app.stage === "production" ? "2048 MB" : "1024 MB",
      },
    });
  },
});
```

---

## Integration with WikiGen Infrastructure

### Using Existing VPC

Reference VPC from Terranix foundation:

```typescript
// In sst.config.ts
const database = new sst.aws.Postgres("Database", {
  vpc: {
    id: "vpc-xxxxx",  // From your Terranix foundation
    securityGroups: ["sg-xxxxx"],
    subnets: ["subnet-xxxxx", "subnet-yyyyy"],
  },
});
```

Get VPC ID:

```bash
cd ~/Config
nix build .#tf-aws-foundation-network
cd result
terraform output vpc_id
```

### Using Existing KMS Key

```typescript
const secret = new sst.aws.Secret("ApiKey", {
  kmsKeyId: "arn:aws:kms:us-west-2:...",  // From your shared KMS
});
```

### Using Existing S3 Bucket

```typescript
// Reference existing bucket
const artifacts = sst.aws.Bucket.get("Artifacts", "wikigen-artifacts");

// Use in Next.js
const web = new sst.aws.Nextjs("WebApp", {
  link: [artifacts],
});
```

---

## Monitoring and Debugging

### CloudWatch Logs

View logs for your Lambda functions:

```bash
# Tail logs in real-time
pnpm sst logs --stage prod --tail

# View specific function
pnpm sst logs --stage prod --function WebApp/Server

# Search logs
pnpm sst logs --stage prod --filter "ERROR"
```

### AWS Console

Open SST console with metrics and logs:

```bash
pnpm sst console --stage prod
```

### CloudWatch Dashboards

SST automatically creates CloudWatch dashboards with:
- Lambda invocations and errors
- CloudFront requests and cache hit ratio
- API latency percentiles (p50, p90, p99)
- DynamoDB/RDS metrics (if used)

Access via AWS Console → CloudWatch → Dashboards

### X-Ray Tracing

Enable X-Ray for distributed tracing:

```typescript
const web = new sst.aws.Nextjs("WebApp", {
  path: "app",
  server: {
    tracing: "active",  // Enable X-Ray
  },
});
```

---

## Performance Optimization

### CloudFront Caching

Configure cache behavior:

```typescript
const web = new sst.aws.Nextjs("WebApp", {
  path: "app",
  invalidation: {
    wait: true,
    paths: ["/*"],  // Invalidate all on deploy
  },
  caching: {
    assets: {
      maxAge: "365 days",  // Cache static assets for 1 year
    },
    server: {
      maxAge: "0 seconds",  // Don't cache SSR by default
    },
  },
});
```

### Image Optimization

Next.js Image Optimization runs on Lambda:

```typescript
// In your Next.js app
import Image from "next/image";

<Image
  src="/hero.jpg"
  width={1200}
  height={630}
  alt="Hero"
  priority  // Preload above-the-fold images
/>
```

**Best Practices:**
- Use `priority` for above-the-fold images
- Use `loading="lazy"` for below-the-fold
- Serve images in WebP/AVIF format
- Use responsive image sizes

### Lambda Cold Starts

Reduce cold start times:

```typescript
const web = new sst.aws.Nextjs("WebApp", {
  server: {
    memory: "2048 MB",  // More memory = faster cold starts
    architecture: "arm64",  // Graviton2 starts faster
  },
  warm: 10,  // Keep 10 instances warm
});
```

### Incremental Static Regeneration (ISR)

Use ISR for pages that change occasionally:

```typescript
// In app/blog/[slug]/page.tsx
export const revalidate = 3600;  // Revalidate every hour

export async function generateStaticParams() {
  const posts = await getPosts();
  return posts.map(post => ({ slug: post.slug }));
}
```

---

## Troubleshooting

### Build Fails

**Symptom**: `pnpm build` or `pnpm sst deploy` fails

**Solutions**:
1. Check Node version: `node --version` (should be 20+)
2. Clear caches: `rm -rf .sst app/.next node_modules`
3. Reinstall: `pnpm install`
4. Check for TypeScript errors: `cd app && pnpm type-check`

### Deployment Fails

**Symptom**: SST deployment fails with AWS errors

**Solutions**:
1. Check AWS credentials: `aws sts get-caller-identity`
2. Check region: `aws configure get region`
3. Check IAM permissions (need CloudFormation, Lambda, S3, CloudFront)
4. Check CloudFormation stack in AWS Console for detailed errors

### Lambda Timeout

**Symptom**: 504 Gateway Timeout errors

**Solutions**:
1. Increase timeout in `sst.config.ts` (max 30s for CloudFront)
2. Optimize slow database queries
3. Use caching (Redis, CloudFront)
4. Move slow operations to background jobs

### Image Optimization Fails

**Symptom**: Images don't load or optimization errors

**Solutions**:
1. Ensure `sharp` is installed: Check `open-next.config.ts`
2. Try x86_64 if ARM64 fails
3. Check image formats are supported
4. Verify image paths are correct

### High Costs

**Symptom**: AWS bill is higher than expected

**Solutions**:
1. Enable CloudFront caching for static assets
2. Use ARM64 (Graviton2) for 20% cost savings
3. Reduce Lambda memory if possible
4. Use ISR instead of SSR where appropriate
5. Set up CloudWatch alarms for cost monitoring

---

## CI/CD Integration

### GitHub Actions

```yaml
# .github/workflows/deploy.yml
name: Deploy to AWS

on:
  push:
    branches: [main]
  pull_request:
    branches: [main]

jobs:
  deploy:
    runs-on: ubuntu-latest
    permissions:
      id-token: write  # Required for OIDC
      contents: read

    steps:
      - uses: actions/checkout@v4

      - uses: DeterminateSystems/nix-installer-action@main
      - uses: DeterminateSystems/magic-nix-cache-action@main

      - name: Enter SST dev shell
        run: nix develop .#sst

      - name: Configure AWS credentials
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: ${{ secrets.AWS_ROLE_ARN }}
          aws-region: us-west-2

      - name: Install dependencies
        run: pnpm install

      - name: Deploy to staging
        if: github.event_name == 'pull_request'
        run: pnpm sst deploy --stage pr-${{ github.event.pull_request.number }}

      - name: Deploy to production
        if: github.event_name == 'push' && github.ref == 'refs/heads/main'
        run: pnpm sst deploy --stage prod
```

### AWS OIDC Setup

Create IAM role for GitHub Actions:

```bash
# Use Terranix to create OIDC role
# See docs/guides/infrastructure/extending-infrastructure.md
```

---

## Best Practices

### Security

1. **Never commit secrets** - Use SOPS or AWS Secrets Manager
2. **Use HTTPS only** - CloudFront enforces this by default
3. **Enable WAF** - Protect against common web attacks
4. **Rotate credentials** - Use short-lived IAM credentials
5. **Limit IAM permissions** - Principle of least privilege

### Performance

1. **Use CloudFront caching** - Cache static assets for 1 year
2. **Optimize images** - Use Next.js Image component
3. **Use ISR** - For pages that change occasionally
4. **Prefetch links** - Use Next.js Link component
5. **Code splitting** - Dynamic imports for large components

### Cost Optimization

1. **Use ARM64** - 20% cheaper than x86_64
2. **Enable caching** - Reduce Lambda invocations
3. **Use ISR** - Cheaper than SSR
4. **Optimize Lambda memory** - Right-size for your workload
5. **Set up cost alerts** - CloudWatch alarms for unexpected costs

### Development

1. **Use stages** - Separate dev, staging, prod
2. **Preview environments** - Deploy PRs to ephemeral stages
3. **Monitor logs** - CloudWatch Logs and X-Ray
4. **Type safety** - Use TypeScript
5. **Test locally** - `pnpm sst:dev` before deploying

---

## Learn More

### Documentation

- [SST Documentation](https://sst.dev/docs)
- [OpenNext Documentation](https://opennext.js.org/)
- [Next.js Documentation](https://nextjs.org/docs)
- [AWS Lambda](https://docs.aws.amazon.com/lambda/)
- [CloudFront](https://docs.aws.amazon.com/cloudfront/)

### WikiGen Infrastructure Guides

- [AWS Infrastructure Overview](./aws-infrastructure.md)
- [Extending Infrastructure](./extending-infrastructure.md)
- [SOPS Secrets Management](../secrets-management/sops.md)

### Example Projects

- Template: `/Users/wikigen/Config/templates/nextjs-sst/`
- Live examples: See SST documentation

---

## Next Steps

1. **Deploy your first app** - Use the template to deploy a test app
2. **Add a database** - Integrate with RDS or DynamoDB
3. **Set up CI/CD** - Automate deployments with GitHub Actions
4. **Monitor performance** - Set up CloudWatch dashboards
5. **Optimize costs** - Enable caching and use ARM64

For help, see the [troubleshooting section](#troubleshooting) or ask in the WikiGen community.
