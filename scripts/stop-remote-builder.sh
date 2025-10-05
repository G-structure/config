#!/usr/bin/env bash
# Stop Linux builder remote Nix builder

set -e

echo "Stopping Linux builder VM..."

# Check and stop launchd service if it's loaded
PLIST_PATH="$HOME/Library/LaunchAgents/com.user.nix-linux-builder.plist"
if launchctl list | grep -q "com.user.nix-linux-builder"; then
    echo "  Unloading launchd service..."
    launchctl unload "$PLIST_PATH" 2>/dev/null || true
    sleep 1
fi

# Kill nix run processes for linux-builder
if pgrep -f "nix run.*linux-builder" > /dev/null; then
    echo "  Stopping nix run processes..."
    pkill -f "nix run.*linux-builder" || true
    sleep 1
fi

# Kill QEMU processes (Linux builder VM)
if pgrep -f "qemu-system.*builder" > /dev/null; then
    echo "  Stopping QEMU VM processes..."
    pkill -f "qemu-system.*builder" || true
    sleep 2
fi

# If QEMU still running, force kill
if pgrep -f "qemu-system.*builder" > /dev/null; then
    echo "  Force stopping QEMU processes..."
    pkill -9 -f "qemu-system.*builder" || true
    sleep 1
fi

# Kill SSH connections to builder
if pgrep -f "ssh.*builder@" > /dev/null; then
    echo "  Closing SSH connections to builder..."
    pkill -f "ssh.*builder@" || true
fi

# Verify builder is stopped
if ssh -p 31022 -o ConnectTimeout=1 -i /etc/nix/builder_ed25519 builder@localhost "echo test" &>/dev/null; then
    echo "  ⚠️  Builder still responding, may need manual intervention"
else
    echo "✓ Linux builder stopped successfully"
fi
