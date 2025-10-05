#!/usr/bin/env bash
# Simple EC2 AMI builder - handles all the complexity for you

set -e

echo "🚀 Building EC2 AMI image..."

# Option 1: Try using configured remote builder
if grep -q "builders = ssh-ng://builder@linux-builder" /etc/nix/nix.conf 2>/dev/null; then
    echo "Using configured Linux builder..."
    nix build .#packages.x86_64-linux.ec2-image \
        --no-link \
        --print-out-paths
    exit 0
fi

# Option 2: Use explicit remote builder
if [ -f /etc/nix/builder_ed25519 ]; then
    echo "Using Linux builder via SSH..."
    nix build \
        --builders "ssh-ng://builder@linux-builder x86_64-linux /etc/nix/builder_ed25519 4 1" \
        .#packages.x86_64-linux.ec2-image \
        --no-link \
        --print-out-paths
    exit 0
fi

# Option 3: Use the remote build script
if [ -x ./scripts/build-ec2-remote.sh ]; then
    echo "Using remote build script..."
    exec ./scripts/build-ec2-remote.sh "$@"
fi

# Option 4: Fail with helpful message
echo "❌ No Linux builder available!"
echo ""
echo "To build EC2 images on macOS, you need a Linux builder."
echo "Run one of these commands to set it up:"
echo ""
echo "  1. Quick setup: ./scripts/setup-remote-builder.sh"
echo "  2. Manual: nix run nixpkgs#darwin.linux-builder.create"
echo ""
exit 1