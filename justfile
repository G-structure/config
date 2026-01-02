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
    sudo nix run --impure --option builders "" .#linux-builder-aarch64


# Rebuild and switch to new configuration
rebuild:
    sudo darwin-rebuild switch --flake .#wikigen-mac

# Rebuild without SOPS secrets (preserves existing secrets, doesn't decrypt new ones)
rebuild-no-secrets:
    sudo darwin-rebuild switch --flake .#wikigen-mac-no-secrets

# Rebuild and restart all services
rebuild-restart:
    @just rebuild
    @echo "🔄 Restarting all services..."
    @just restart-user-services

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

# Restart linux builder services (both aarch64 and x86_64)
restart-builder:
    launchctl kickstart -k gui/$(id -u)/org.nixos.nix-linux-builder-aarch64
    launchctl kickstart -k gui/$(id -u)/org.nixos.nix-linux-builder-x86_64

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
    -launchctl kickstart -kp gui/$(id -u)/org.nixos.nix-linux-builder-aarch64
    -launchctl kickstart -kp gui/$(id -u)/org.nixos.nix-linux-builder-x86_64
    -launchctl kickstart -kp gui/$(id -u)/org.nix-community.home.ledger-gpg-agent
    -launchctl kickstart -kp gui/$(id -u)/org.nix-community.home.ledger-ssh-agent
    -launchctl kickstart -kp gui/$(id -u)/org.nix-community.home.gpg-agent
    -launchctl kickstart -kp gui/$(id -u)/org.nixos.colima

# Full rebuild with all service restarts
full-rebuild:
    @echo "🔨 Stopping builder VM and cleaning disk images..."
    -launchctl stop gui/$(id -u)/org.nixos.nix-linux-builder-aarch64 2>/dev/null
    -launchctl stop gui/$(id -u)/org.nixos.nix-linux-builder-x86_64 2>/dev/null
    -docker-builder stop
    -docker-builder remove
    -rm -f nixos.qcow2
    -rm -f nixos-x86_64.qcow2
    @echo "🔧 Rebuilding system configuration..."
    sudo darwin-rebuild switch --flake .#wikigen-mac
    sudo launchctl kickstart -k system/systems.determinate.nix-daemon
    @echo "🚀 Restarting services with fresh builder VM..."
    #-launchctl kickstart -k gui/$(id -u)/org.nixos.nix-linux-builder-aarch64
    #-launchctl kickstart -k gui/$(id -u)/org.nixos.nix-linux-builder-x86_64 2>/dev/null || true
    -launchctl kickstart -k gui/$(id -u)/org.nix-community.home.ledger-gpg-agent
    -launchctl kickstart -k gui/$(id -u)/org.nix-community.home.ledger-ssh-agent
    -launchctl kickstart -k gui/$(id -u)/org.nix-community.home.gpg-agent
    -launchctl kickstart -k gui/$(id -u)/org.nixos.colima
    #-docker-builder start

# Check builder status (separate VMs for aarch64 and x86_64)
check-builder:
    @echo "=== Checking aarch64 builder (port 31022) ==="
    @ssh -p 31022 -i ~/.nix-linux-builder/builder_ed25519 -o ConnectTimeout=5 builder@localhost echo "✓ aarch64 builder is running" || echo "✗ aarch64 builder is not running"
    @echo ""
    @echo "=== Checking x86_64 builder (port 31023) ==="
    @ssh -p 31023 -i ~/.nix-linux-builder/builder_ed25519 -o ConnectTimeout=5 builder@localhost echo "✓ x86_64 builder is running" || echo "✗ x86_64 builder is not running"
    @echo ""
    @echo "Note: x86_64 builder runs qemu-system-x86_64 for proper x86_64 support (no emulation)"

# View builder logs (aarch64 by default)
logs-builder arch="aarch64":
    tail -f ~/Library/Logs/nix-linux-builder/stderr-{{arch}}.log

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
    @echo ""
    @echo "=== Linux Builders ==="
    @echo "aarch64 builder (port 31022): $(launchctl list | grep -q nix-linux-builder-aarch64 && echo 'running' || echo 'stopped')"
    @echo "x86_64 builder (port 31023):  $(launchctl list | grep -q nix-linux-builder-x86_64 && echo 'running' || echo 'stopped')"

# Restart all Ledger-related services (GPG + SSH)
restart-ledger:
    @just restart-gpg-agent
    @just restart-ledger-gpg
    @just restart-ledger-ssh

# Stop Colima and Docker to save battery
docker-stop:
    @echo "🛑 Stopping Docker and Colima..."
    -docker stop $(docker ps -aq) 2>/dev/null || true
    -/opt/homebrew/bin/colima stop default 2>/dev/null || true
    -launchctl stop gui/$(id -u)/org.nixos.colima 2>/dev/null || true
    @echo "✅ Docker and Colima stopped"

# Start Colima and Docker
docker-start:
    @echo "🚀 Starting Colima and Docker..."
    @if /opt/homebrew/bin/colima list 2>&1 | grep -q "Broken"; then \
        echo "⚠️  Colima instance is broken, recreating..."; \
        /opt/homebrew/bin/colima delete default --force; \
    fi
    launchctl kickstart -k gui/$(id -u)/org.nixos.colima
    @echo "⏳ Waiting for Docker to be ready (may take 30s)..."
    @for i in {1..30}; do \
        if docker info &>/dev/null; then \
            echo "✅ Colima and Docker started"; \
            exit 0; \
        fi; \
        sleep 1; \
    done; \
    echo "⚠️  Docker startup timeout - check logs: tail -f ~/Library/Logs/colima/stderr.log"
