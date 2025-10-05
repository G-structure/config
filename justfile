# Nix Darwin Management Commands

# Default recipe - show available commands
default:
    @just --list

# Bootstrap: Initial setup with SOPS and builder secrets
bootstrap:
    @echo "🚀 Bootstrapping system configuration..."
    @echo ""
    @echo "Step 1: Initial rebuild (linux-builder auto-disabled without secrets)..."
    sudo darwin-rebuild switch --flake .#wikigen-mac
    @echo ""
    @echo "Step 2: Initializing SOPS secrets..."
    ./scripts/init-sops.sh
    @echo ""
    @echo "Step 3: Generating builder SSH keys..."
    ./scripts/sops-secret.sh generate-ssh builder/ssh_key ed25519
    @echo ""
    @echo "Step 4: Final rebuild (linux-builder auto-enabled with secrets)..."
    sudo darwin-rebuild switch --flake .#wikigen-mac
    @echo ""
    @echo "✅ Bootstrap complete!"
    sudo chmod 640 /etc/nix/builder_ed25519 && ls -la  /etc/nix/builder_ed25519
    sudo nix run --impure --option builders "" .#linux-builder-aarch64


# Rebuild and switch to new configuration
rebuild:
    sudo darwin-rebuild switch --flake .#wikigen-mac

# Build without switching (test configuration)
build:
    darwin-rebuild build --flake .#wikigen-mac

# Update flake inputs and rebuild
update:
    nix flake update
    sudo darwin-rebuild switch --flake .#wikigen-mac

# Restart nix daemon
restart-daemon:
    sudo launchctl kickstart -k system/systems.determinate.nix-daemon

# Restart linux builder service
restart-builder:
    launchctl kickstart -k gui/$(id -u)/org.nixos.nix-linux-builder-aarch64

# Restart ledger GPG agent
restart-ledger-gpg:
    launchctl kickstart -k gui/$(id -u)/org.nix-community.home.ledger-gpg-agent

# Restart ledger SSH agent
restart-ledger-ssh:
    launchctl kickstart -k gui/$(id -u)/org.nix-community.home.ledger-ssh-agent

# Restart system GPG agent
restart-gpg-agent:
    launchctl kickstart -k gui/$(id -u)/org.nix-community.home.gpg-agent

# Restart colima service
restart-colima:
    launchctl kickstart -k gui/$(id -u)/org.nixos.colima

# Restart all user services
restart-user-services:
    -launchctl kickstart -k gui/$(id -u)/org.nixos.nix-linux-builder-aarch64
    -launchctl kickstart -k gui/$(id -u)/org.nix-community.home.ledger-gpg-agent
    -launchctl kickstart -k gui/$(id -u)/org.nix-community.home.ledger-ssh-agent
    -launchctl kickstart -k gui/$(id -u)/org.nix-community.home.gpg-agent
    -launchctl kickstart -k gui/$(id -u)/org.nixos.colima

# Full rebuild with all service restarts
full-rebuild:
    sudo darwin-rebuild switch --flake .#wikigen-mac
    sudo launchctl kickstart -k system/systems.determinate.nix-daemon
    -launchctl kickstart -k gui/$(id -u)/org.nixos.nix-linux-builder-aarch64
    -launchctl kickstart -k gui/$(id -u)/org.nix-community.home.ledger-gpg-agent
    -launchctl kickstart -k gui/$(id -u)/org.nix-community.home.ledger-ssh-agent
    -launchctl kickstart -k gui/$(id -u)/org.nix-community.home.gpg-agent
    -launchctl kickstart -k gui/$(id -u)/org.nixos.colima

# Check builder status
check-builder:
    ssh -p 31022 -i /etc/nix/builder_ed25519 builder@localhost echo "Builder is running"

# View builder logs
logs-builder:
    tail -f ~/Library/Logs/nix-linux-builder/stderr-aarch64.log

# Check flake validity
check:
    nix flake check

# Clean up old generations (keeps last 3)
clean:
    sudo nix-collect-garbage --delete-older-than 30d
    nix-collect-garbage --delete-older-than 30d

# List all active nix-related services
list-services:
    @echo "=== User Services ==="
    @launchctl list | grep -E "(nix|ledger|gpg|colima)" || echo "No services found"
    @echo ""
    @echo "=== Service Files ==="
    @ls -1 ~/Library/LaunchAgents/ | grep -E "(nix|ledger|gpg|colima)" || echo "No plist files found"
