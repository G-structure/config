#!/usr/bin/env bash
# Setup Linux builder as a remote Nix builder

set -e

echo "Setting up Linux builder as remote Nix builder..."

# Check if SSH key exists (indicates builder was previously set up)
if [ ! -f /etc/nix/builder_ed25519 ]; then
    echo "❌ Builder SSH key not found at /etc/nix/builder_ed25519"
    echo "Creating builder for the first time..."
    nix run nixpkgs#darwin.linux-builder
    exit 0
fi

# Check current configuration
NIX_CONF="/etc/nix/nix.custom.conf"
BUILDER_LINE="builders = ssh-ng://builder@linux-builder aarch64-linux,x86_64-linux /etc/nix/builder_ed25519 4 1 kvm,big-parallel,nixos-test"

# Verify config exists
if ! grep -q "builders = ssh-ng://builder@linux-builder" "$NIX_CONF" 2>/dev/null; then
    echo "⚠️  Builder not configured in $NIX_CONF"
    echo "Adding remote builder configuration..."

    # Remove old localhost:31022 line if it exists
    if grep -q "builders = ssh-ng://builder@localhost:31022" "$NIX_CONF" 2>/dev/null; then
        echo "Removing old localhost:31022 configuration..."
        sudo sed -i.bak '/builders = ssh-ng:\/\/builder@localhost:31022/d' "$NIX_CONF"
    fi

    echo "" | sudo tee -a "$NIX_CONF"
    echo "# Remote Linux builder for cross-compilation" | sudo tee -a "$NIX_CONF"
    echo "$BUILDER_LINE" | sudo tee -a "$NIX_CONF"
    echo "builders-use-substitutes = true" | sudo tee -a "$NIX_CONF"
    echo "✓ Configuration added"
else
    echo "✓ Builder already configured in $NIX_CONF"
fi

# Check if builder is already running
echo ""
echo "Testing connection to Linux builder..."
if ssh -p 31022 -o ConnectTimeout=3 -i /etc/nix/builder_ed25519 builder@localhost "echo 'Connection successful'" 2>/dev/null; then
    echo "✓ Linux builder is already running and accessible"
else
    echo "⚠️  Builder not responding, starting VM..."
    echo "  (This will run in the background)"
    echo ""
    nix run nixpkgs#darwin.linux-builder &
    BUILDER_PID=$!

    # Wait for builder to become available
    echo "  Waiting for builder to start..."
    for i in {1..30}; do
        sleep 2
        if ssh -p 31022 -o ConnectTimeout=1 -i /etc/nix/builder_ed25519 builder@localhost "echo 'test'" &>/dev/null; then
            echo "  ✓ Builder is now accessible (after ${i}0s)"
            break
        fi
        echo -n "."
    done
    echo ""
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "Setup complete! You can now build Linux packages:"
echo ""
echo "  # Build x86_64 EC2 image (uses emulation, slower)"
echo "  nix build .#packages.x86_64-linux.ec2-image"
echo ""
echo "  # Build ARM EC2 image (native, faster)"
echo "  nix build .#packages.aarch64-linux.ec2-image-arm"
echo ""
echo "💡 The builder is configured as a launchd agent and will"
echo "   auto-start on login after running: darwin-rebuild switch"
echo ""
echo "⚠️  x86_64 builds use QEMU emulation and will be slower"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""