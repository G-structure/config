#!/usr/bin/env bash
# Build EC2 AMI image from macOS

set -e

echo "Building EC2 AMI image..."

# Option 1: Using Docker with linux/amd64 platform
if command -v docker &> /dev/null; then
    echo "Using Docker to build x86_64-linux image..."

    # Ensure Colima is running with x86_64 support
    if command -v colima &> /dev/null; then
        if ! colima status &>/dev/null; then
            echo "Starting Colima with x86_64 emulation..."
            colima start --arch x86_64 --cpu 4 --memory 8
        fi
    fi

    # Build using Docker with Nix
    docker run --rm -it \
        --platform linux/amd64 \
        -v "$(pwd)":/workspace \
        -w /workspace \
        nixos/nix:latest \
        nix build --extra-experimental-features "nix-command flakes" \
        .#packages.x86_64-linux.ec2-image \
        --no-link --print-out-paths
else
    echo "Docker not available. Trying direct build with emulation..."

    # Option 2: Direct build with QEMU emulation (slower)
    nix build .#packages.x86_64-linux.ec2-image \
        --system x86_64-linux \
        --extra-platforms x86_64-linux \
        --no-link --print-out-paths
fi

echo "Build complete! The image path will be printed above."
echo "You can convert this to an AMI using AWS CLI or upload to S3."