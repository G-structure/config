---
title: Cloud Deployment Guide
description: Guide to cloud deployment capabilities including AWS EC2, GCP GCE, Docker, and Infrastructure as Code
---

This guide covers the new cloud deployment capabilities added to the Nix configuration.

## Overview

We've integrated powerful patterns from various submodules to enable:
- Cloud image generation (AWS EC2, GCP GCE)
- Optimized Docker container builds
- Infrastructure as Code with Terranix
- Non-NixOS Linux deployment with system-manager
- Go and Node.js project support

## Cloud Images

### Building AWS EC2 AMIs

```bash
# Build x86_64 AMI
nix build .#packages.x86_64-linux.ec2-image

# Build ARM AMI
nix build .#packages.aarch64-linux.ec2-image-arm
```

The resulting AMI can be uploaded to AWS using the AWS CLI or custom scripts.

### Building GCP GCE Images

```bash
# Build GCE image
nix build .#packages.x86_64-linux.gce-image

# Package and upload
tar -Sczf disk.raw.tar.gz result
gsutil cp disk.raw.tar.gz gs://your-bucket/
gcloud compute images create nixos-$(date +%Y%m%d) \
  --source-uri gs://your-bucket/disk.raw.tar.gz
```

## Docker Containers

We now use `dockerTools.streamLayeredImage` for optimized container builds with better caching:

```bash
# Build Docker images
nix build .#ledger-agent-docker
nix build .#ai-clis-docker
nix build .#dev-container

# Load into Docker
./result | docker load

# Or push directly with Skopeo (no Docker daemon required)
skopeo copy oci-archive:result docker://registry.example.com/image:tag
```

### Key Features
- **maxLayers**: Optimizes layer caching (up to 120 layers)
- **fakeNss**: Provides user/group resolution in minimal containers
- **Proper SSL certificates**: Includes cacert for HTTPS support

## Infrastructure as Code

### Terraform with Terranix

Generate Terraform configurations from Nix:

```bash
# Build AWS infrastructure
nix build .#packages.aarch64-darwin.tf-aws
cd result && terraform init && terraform apply

# Build GCP infrastructure
nix build .#packages.aarch64-darwin.tf-gcp
cd result && terraform init && terraform apply
```

### What's Included
- VPC and networking setup
- Security groups / firewall rules
- S3 / GCS storage buckets
- ECR / Artifact Registry for container images
- IAM roles and service accounts

## System-Manager Deployment

Deploy to non-NixOS Linux systems (Ubuntu, Debian, etc.):

```bash
# Build configuration
nix build .#systemConfigs.default

# Deploy to remote host
nix run github:numtide/system-manager -- switch --flake .#default
```

This creates systemd services and manages packages without requiring full NixOS.

## Language Support

### Go Projects with gomod2nix

The flake now includes gomod2nix overlay for building Go applications:

```nix
pkgs.buildGoApplication {
  pname = "my-app";
  version = "1.0.0";
  src = ./.;
  modules = ./gomod2nix.toml;
}
```

### Node.js with pnpm

Support for pnpm-based Node.js projects (see pastebin example):

```nix
pkgs.stdenv.mkDerivation {
  pname = "frontend";
  nativeBuildInputs = [ pkgs.nodejs pnpm pnpm.configHook ];
  pnpmDeps = pnpm.fetchDeps { ... };
}
```

## Helper Script

Use the provided helper script for common operations:

```bash
# List all available builds
./scripts/cloud-ops.sh list

# Build EC2 AMI
./scripts/cloud-ops.sh build-ec2

# Build Docker images
./scripts/cloud-ops.sh build-docker

# Deploy infrastructure
./scripts/cloud-ops.sh deploy-terraform aws
```

## Configuration Files

### Cloud Base Modules
- `nix/modules/cloud/ec2-base.nix` - AWS EC2 configuration
- `nix/modules/cloud/gce-base.nix` - GCP GCE configuration

### Host Configurations
- `hosts/ec2-instance.nix` - EC2 instance specifics
- `hosts/gce-instance.nix` - GCE instance specifics

### Infrastructure
- `nix/infra/aws.nix` - AWS Terraform configuration
- `nix/infra/gcp.nix` - GCP Terraform configuration

### Docker Images
- `nix/packages/docker-images.nix` - Container definitions

## Best Practices

1. **Use lib.mkDefault**: Allow overrides in host configurations
2. **Layer optimization**: Use maxLayers in Docker builds for caching
3. **Minimal images**: Only include necessary packages
4. **Security**: Disable password auth, use SSH keys
5. **Garbage collection**: Enable automatic cleanup in cloud instances

## Future Enhancements

Consider adding:
- Kubernetes manifests with Kubenix
- GitOps with Flux/ArgoCD
- Impermanence for ephemeral root filesystems
- NixOS VM tests for validation
- Binary cache with Cachix/Attic

## Troubleshooting

### Docker Build Issues
- Ensure files are added to git (Nix only sees tracked files)
- Check pnpm hash mismatches (set to "" and rebuild for new hash)

### Cloud Image Boot Issues
- Verify console output with `console=ttyS0` kernel param
- Check cloud-init logs for metadata issues
- Ensure proper IAM roles for SSM/Guest agents

### Terraform State
- Configure backend before applying
- Use remote state in S3/GCS for teams
- Enable state locking to prevent conflicts