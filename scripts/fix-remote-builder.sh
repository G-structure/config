#!/usr/bin/env bash
# Fix the linux-builder chicken-egg problem
# This script temporarily disables remote builders, builds the VM, then re-enables them

set -e

echo "=== Linux Builder Fix Script ==="
echo ""

NIX_CONF="/etc/nix/nix.custom.conf"
BACKUP_CONF="${NIX_CONF}.backup-$(date +%s)"

# Step 1: Backup and temporarily disable remote builders
echo "Step 1: Temporarily disabling remote builders to break dependency cycle..."
if grep -q "^builders = ssh-ng://builder@linux-builder" "$NIX_CONF" 2>/dev/null; then
    echo "  Creating backup: $BACKUP_CONF"
    sudo cp "$NIX_CONF" "$BACKUP_CONF"

    echo "  Commenting out builders line..."
    sudo sed -i.tmp 's/^builders = ssh-ng:\/\/builder@linux-builder/#builders = ssh-ng:\/\/builder@linux-builder/' "$NIX_CONF"
    sudo sed -i.tmp 's/^builders-use-substitutes/#builders-use-substitutes/' "$NIX_CONF"
    sudo rm "${NIX_CONF}.tmp"

    echo "  ✓ Remote builders disabled"
else
    echo "  ℹ️  Remote builders already disabled or not configured"
fi

# Step 2: Stop the failing launchd service
echo ""
echo "Step 2: Stopping existing linux-builder launchd service..."
launchctl unload ~/Library/LaunchAgents/org.nix-community.home.nix-linux-builder.plist 2>/dev/null || true
echo "  ✓ Service stopped"

# Step 3: Build the linux-builder package using the flake
echo ""
echo "Step 3: Building linux-builder from flake (this will take a few minutes)..."
echo "  Note: This uses local emulation for aarch64-linux, so it may be slow"
nix build .#linux-builder --no-link

# Step 4: Create or update the SSH key
echo ""
echo "Step 4: Setting up SSH key for builder..."
if [ ! -f /etc/nix/builder_ed25519 ]; then
    echo "  Creating SSH key pair..."
    ssh-keygen -t ed25519 -f builder_ed25519 -N "" -C "nix-darwin-builder"
    echo "  Installing to /etc/nix/..."
    sudo mkdir -p /etc/nix
    sudo mv builder_ed25519 /etc/nix/
    sudo mv builder_ed25519.pub /etc/nix/
    sudo chmod 600 /etc/nix/builder_ed25519
    echo "  ✓ SSH key created"
else
    echo "  ✓ SSH key already exists"
fi

# Step 5: Update the launchd plist to use the flake
echo ""
echo "Step 5: Updating launchd plist to use flake-based builder..."
cat > ~/Library/LaunchAgents/org.nix-community.home.nix-linux-builder.plist << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple Computer//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>EnvironmentVariables</key>
	<dict>
		<key>PATH</key>
		<string>/nix/var/nix/profiles/default/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
	</dict>
	<key>KeepAlive</key>
	<true/>
	<key>Label</key>
	<string>org.nix-community.home.nix-linux-builder</string>
	<key>ProcessType</key>
	<string>Background</string>
	<key>ProgramArguments</key>
	<array>
		<string>/bin/sh</string>
		<string>-c</string>
		<string>cd /Users/wikigen/Config && /nix/var/nix/profiles/default/bin/nix run .#linux-builder</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>StandardErrorPath</key>
	<string>/Users/wikigen/Library/Logs/nix-linux-builder/stderr.log</string>
	<key>StandardOutPath</key>
	<string>/Users/wikigen/Library/Logs/nix-linux-builder/stdout.log</string>
	<key>ThrottleInterval</key>
	<integer>10</integer>
	<key>WorkingDirectory</key>
	<string>/Users/wikigen/Config</string>
</dict>
</plist>
EOF
echo "  ✓ Plist updated to use flake"

# Step 6: Re-enable remote builders
echo ""
echo "Step 6: Re-enabling remote builders..."
if [ -f "$BACKUP_CONF" ]; then
    sudo sed -i.tmp 's/^#builders = ssh-ng:\/\/builder@linux-builder/builders = ssh-ng:\/\/builder@linux-builder/' "$NIX_CONF"
    sudo sed -i.tmp 's/^#builders-use-substitutes/builders-use-substitutes/' "$NIX_CONF"
    sudo rm "${NIX_CONF}.tmp"
    echo "  ✓ Remote builders re-enabled"
fi

# Step 7: Restart the launchd service
echo ""
echo "Step 7: Starting linux-builder service..."
launchctl load ~/Library/LaunchAgents/org.nix-community.home.nix-linux-builder.plist

# Wait for builder to start
echo ""
echo "Step 8: Waiting for builder to become available (up to 60 seconds)..."
for i in {1..30}; do
    if ssh -p 31022 -o ConnectTimeout=1 -i /etc/nix/builder_ed25519 builder@localhost "echo 'test'" &>/dev/null; then
        echo "  ✓ Builder is now accessible! (after $((i*2))s)"
        BUILDER_READY=true
        break
    fi
    sleep 2
    echo -n "."
done
echo ""

if [ "$BUILDER_READY" = "true" ]; then
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "✅ SUCCESS! Linux builder is now running and ready"
    echo ""
    echo "You can now build x86_64-linux packages:"
    echo "  sudo nix build .#packages.x86_64-linux.ec2-image"
    echo ""
    echo "The builder will auto-start on login via launchd"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
else
    echo ""
    echo "⚠️  WARNING: Builder did not become available after 60s"
    echo ""
    echo "Check logs:"
    echo "  tail -f ~/Library/Logs/nix-linux-builder/stderr.log"
    echo ""
    echo "Try manually starting:"
    echo "  nix run .#linux-builder"
fi
