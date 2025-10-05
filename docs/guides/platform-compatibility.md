---
title: Platform Build Compatibility Guide
description: Guide to platform-specific build capabilities and cross-compilation
---

## Build Matrix

Not all outputs can be built on all platforms. Here's what you can build on each system:

### From macOS (aarch64-darwin)

✅ **Can Build:**
- Docker images (all platforms via cross-compilation)
  - `nix build .#ledger-agent-docker`
  - `nix build .#ai-clis-docker`
  - `nix build .#dev-container`
- macOS packages
  - `nix build .#ai-clis`
  - `nix build .#ledger-agent`
- Terraform configurations
  - `nix build .#packages.aarch64-darwin.tf-aws`
  - `nix build .#packages.aarch64-darwin.tf-gcp`
- Development shells
  - `nix develop`
  - `nix develop .#docs`

❌ **Cannot Build Directly:**
- Linux cloud images (EC2, GCE)
- NixOS configurations
- Linux-specific packages

### From Linux (x86_64-linux)

✅ **Can Build:**
- Cloud images
  - `nix build .#packages.x86_64-linux.ec2-image`
  - `nix build .#packages.x86_64-linux.gce-image`
- Docker images (native)
- Linux packages
- NixOS configurations
- Terraform configurations

❌ **Cannot Build:**
- macOS (Darwin) configurations
- macOS-specific packages

## Solutions for Cross-Platform Builds

### Option 1: Remote Builders

Configure a Linux remote builder to build Linux images from macOS:

```nix
# ~/.config/nix/builders
ssh://builder@linux-host x86_64-linux,aarch64-linux - 8 - - -
```

Then build with:
```bash
nix build .#packages.x86_64-linux.ec2-image --builders @/Users/$USER/.config/nix/builders
```

### Option 2: GitHub Actions

Use CI/CD to build platform-specific artifacts:

```yaml
# .github/workflows/build.yml
name: Build Cloud Images
on: push

jobs:
  build-ec2:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: cachix/install-nix-action@v27
      - run: nix build .#packages.x86_64-linux.ec2-image
```

### Option 3: Docker-in-Docker

Build Linux images inside a Docker container:

```bash
# Run a NixOS container
docker run -it -v $PWD:/workspace nixos/nix

# Inside the container
cd /workspace
nix build .#packages.x86_64-linux.ec2-image
```

### Option 4: Cloud Build Services

Use services like:
- **Nixbuild.net**: Cloud builders for Nix
- **Cachix**: Build and cache service
- **AWS CodeBuild**: For AWS-specific builds

## Platform-Specific Commands

### macOS Users

```bash
# Build Docker images (works on macOS)
nix build .#ledger-agent-docker
./result | docker load

# Build Terraform configs (works on macOS)
nix build .#packages.aarch64-darwin.tf-aws
cd result && terraform init

# For Linux images, use remote builder or CI
# This will fail on macOS without remote builder:
# nix build .#packages.x86_64-linux.ec2-image
```

### Linux Users

```bash
# Build cloud images (Linux only)
nix build .#packages.x86_64-linux.ec2-image
nix build .#packages.x86_64-linux.gce-image

# Build ARM images (on ARM Linux or with emulation)
nix build .#packages.aarch64-linux.ec2-image-arm
```

## Docker Images Are Universal

Docker images built with Nix can run on any platform that supports Docker:

```bash
# Build on macOS
nix build .#ledger-agent-docker

# Load and run on macOS, Linux, or Windows
./result | docker load
docker run ledger-agent:latest
```

This works because:
1. Nix cross-compiles the Linux binaries
2. Docker images are always Linux containers
3. Docker Desktop handles the virtualization

## Checking Your Platform

```bash
# Check your system
nix eval --impure --expr 'builtins.currentSystem'
# Output: "aarch64-darwin" on Apple Silicon Mac
# Output: "x86_64-linux" on Intel Linux
```

## Build Requirements

### For Cloud Images
- Linux build host (native or remote)
- ~4GB RAM minimum
- ~10GB disk space

### For Docker Images
- Any platform with Nix
- Docker or Podman (for loading/running)
- ~2GB disk space per image

### For Terraform
- Any platform with Nix
- Terraform CLI (optional, for applying)

## Troubleshooting

### "error: a 'x86_64-linux' with features {} is required"
You're trying to build Linux packages on macOS. Use a remote builder or Docker.

### "error: attribute 'packages.aarch64-darwin.ec2-image' missing"
Cloud images are only defined for Linux systems. Check the flake outputs for your platform.

### Docker build succeeds but won't load
Ensure Docker daemon is running:
```bash
# macOS
colima start

# Linux
sudo systemctl start docker
```