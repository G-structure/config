#!/usr/bin/env bash
# Setup aarch64-linux builder (native ARM64, no emulation)
# This builder will handle aarch64-linux builds natively on Apple Silicon

set -e

echo "=== Setting up aarch64-linux Builder ==="
echo ""

# Step 1: Build the aarch64 builder
echo "Step 1: Building aarch64-linux builder package..."
echo "  (This is a native build, should be relatively fast)"
if nix build .#linux-builder-aarch64 --option builders "" --no-link; then
    echo "  ✓ Builder built successfully"
else
    echo "  ❌ Failed to build builder package"
    exit 1
fi

# Step 2: Set up SSH keys
echo ""
echo "Step 2: Setting up SSH keys..."
if [ ! -f /etc/nix/builder_ed25519 ]; then
    echo "  Creating SSH key pair for aarch64 builder..."
    ssh-keygen -t ed25519 -f builder_ed25519 -N "" -C "nix-darwin-builder-aarch64"
    echo "  Installing to /etc/nix/ (requires sudo)..."
    sudo mkdir -p /etc/nix
    sudo mv builder_ed25519 /etc/nix/
    sudo mv builder_ed25519.pub /etc/nix/
    sudo chmod 600 /etc/nix/builder_ed25519
    echo "  ✓ SSH key created"
else
    echo "  ✓ SSH key already exists at /etc/nix/builder_ed25519"
fi

# Step 3: Create launchd plist
echo ""
echo "Step 3: Creating launchd service for aarch64 builder..."
mkdir -p ~/Library/LaunchAgents
mkdir -p ~/Library/Logs/nix-linux-builder

cat > ~/Library/LaunchAgents/org.nix-community.home.nix-linux-builder-aarch64.plist << 'EOF'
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
	<string>org.nix-community.home.nix-linux-builder-aarch64</string>
	<key>ProcessType</key>
	<string>Background</string>
	<key>ProgramArguments</key>
	<array>
		<string>/bin/sh</string>
		<string>-c</string>
		<string>cd /Users/wikigen/Config && /nix/var/nix/profiles/default/bin/nix run .#linux-builder-aarch64 -- --option builders ""</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>StandardErrorPath</key>
	<string>/Users/wikigen/Library/Logs/nix-linux-builder/stderr-aarch64.log</string>
	<key>StandardOutPath</key>
	<string>/Users/wikigen/Library/Logs/nix-linux-builder/stdout-aarch64.log</string>
	<key>ThrottleInterval</key>
	<integer>10</integer>
	<key>WorkingDirectory</key>
	<string>/Users/wikigen/Config</string>
</dict>
</plist>
EOF
echo "  ✓ Launchd plist created"

# Step 4: Stop old builder service if running
echo ""
echo "Step 4: Stopping any old builder services..."
launchctl unload ~/Library/LaunchAgents/org.nix-community.home.nix-linux-builder.plist 2>/dev/null || true
launchctl unload ~/Library/LaunchAgents/org.nix-community.home.nix-linux-builder-aarch64.plist 2>/dev/null || true
echo "  ✓ Old services stopped"

# Step 5: Start the aarch64 builder
echo ""
echo "Step 5: Starting aarch64 builder service..."
launchctl load ~/Library/LaunchAgents/org.nix-community.home.nix-linux-builder-aarch64.plist
echo "  ✓ Service loaded"

# Step 6: Wait for builder to become available
echo ""
echo "Step 6: Waiting for builder to start (up to 60 seconds)..."
BUILDER_READY=false
for i in {1..30}; do
    if ssh -p 31022 -o ConnectTimeout=1 -i /etc/nix/builder_ed25519 builder@localhost "echo 'test'" &>/dev/null; then
        echo "  ✓ Builder is accessible! (after $((i*2))s)"
        BUILDER_READY=true
        break
    fi
    sleep 2
    printf "."
done
echo ""

if [ "$BUILDER_READY" = "true" ]; then
    # Step 7: Configure Nix to use the builder
    echo ""
    echo "Step 7: Configuring Nix to use aarch64 builder..."
    echo "  This requires sudo to edit /etc/nix/nix.custom.conf"

    NIX_CONF="/etc/nix/nix.custom.conf"

    # Remove old builder config if present
    if grep -q "^builders = ssh-ng://builder@linux-builder" "$NIX_CONF" 2>/dev/null; then
        echo "  Removing old builder configuration..."
        sudo sed -i.bak '/^builders = ssh-ng:\/\/builder@linux-builder/d' "$NIX_CONF"
        sudo sed -i.bak '/^builders-use-substitutes/d' "$NIX_CONF"
    fi

    # Add new aarch64 builder config
    if ! grep -q "ssh-ng://builder@linux-builder-aarch64" "$NIX_CONF" 2>/dev/null; then
        echo "  Adding aarch64 builder configuration..."
        echo "" | sudo tee -a "$NIX_CONF" > /dev/null
        echo "# ARM64 Linux builder (native on Apple Silicon)" | sudo tee -a "$NIX_CONF" > /dev/null
        echo "builders = ssh-ng://builder@linux-builder-aarch64 aarch64-linux - 4 1 kvm,big-parallel,nixos-test" | sudo tee -a "$NIX_CONF" > /dev/null
        echo "builders-use-substitutes = true" | sudo tee -a "$NIX_CONF" > /dev/null
        echo "  ✓ Builder configured"
    else
        echo "  ✓ Builder already configured"
    fi

    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "✅ SUCCESS! aarch64-linux builder is running"
    echo ""
    echo "You can now build aarch64-linux packages:"
    echo "  nix build .#packages.aarch64-linux.ec2-image-arm"
    echo ""
    echo "Test the builder:"
    echo "  ssh -p 31022 -i /etc/nix/builder_ed25519 builder@localhost"
    echo ""
    echo "View logs:"
    echo "  tail -f ~/Library/Logs/nix-linux-builder/stderr-aarch64.log"
    echo ""
    echo "Next steps:"
    echo "  • Run 'darwin-rebuild switch --flake .#wikigen-mac' to apply SSH config"
    echo "  • To build x86_64 images, set up the x86_64 builder with:"
    echo "    ./scripts/setup-x86_64-builder.sh (TODO: not yet created)"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
else
    echo ""
    echo "⚠️  WARNING: Builder did not start within 60 seconds"
    echo ""
    echo "Check logs:"
    echo "  tail -f ~/Library/Logs/nix-linux-builder/stderr-aarch64.log"
    echo "  tail -f ~/Library/Logs/nix-linux-builder/stdout-aarch64.log"
    echo ""
    echo "Try starting manually:"
    echo "  nix run .#linux-builder-aarch64"
    exit 1
fi
