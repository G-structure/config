# Linux Builder Documentation

## Overview

This project includes a custom Linux builder configuration that enables building Linux packages on macOS using Nix. The builder runs as a lightweight VM managed entirely through the Nix configuration.

## Architecture

The Linux builder is configured to work with **Determinate Nix**, which requires `nix.enable = false` in the Darwin configuration. This prevents us from using the standard `nix.linux-builder` module, so we implement a custom solution.

### Key Components

1. **Module**: `nix/modules/darwin/linux-builder.nix`
   - Defines a custom service (`services.linux-builder-custom`)
   - Manages the launchd service for the VM
   - Configures `/etc/nix/machines` for remote building

2. **SSH Configuration**: `nix/modules/darwin-base.nix`
   - Defines SSH hosts for connecting to the builder
   - Supports both aarch64 and x86_64 builders (x86_64 currently disabled)

3. **Flake Integration**: Everything is managed declaratively through the flake

## How It Works

### VM Management
- The builder runs as a QEMU VM via `nixpkgs#darwin.linux-builder`
- Managed by a launchd service (`org.nixos.linux-builder`)
- Starts automatically on boot
- Runs on port 31022 for aarch64 Linux builds

### SSH Keys
- Uses the standard darwin.linux-builder SSH keys
- Located at `/etc/nix/builder_ed25519`
- Generated automatically by the darwin.linux-builder package

### Builder Configuration
The `/etc/nix/machines` file is managed by Nix and contains:
```
ssh-ng://builder@localhost:31022 aarch64-linux /etc/nix/builder_ed25519 4 1 kvm,benchmark,big-parallel,nixos-test - -
```

This tells Nix:
- Use SSH-NG protocol to connect to `builder@localhost:31022`
- The builder supports `aarch64-linux` system
- Use the SSH key at `/etc/nix/builder_ed25519`
- Allocate up to 4 jobs, 1 build user
- Supports features: kvm, benchmark, big-parallel, nixos-test

## Usage

### Building Linux Packages

Build a specific Linux package:
```bash
nix build nixpkgs#legacyPackages.aarch64-linux.hello
```

The package will be built inside the Linux VM and the result will be available locally.

### Checking Builder Status

Use the justfile commands:
```bash
# Check if builder is running
just check-builder

# View builder logs
just logs-builder

# Restart the builder
just restart-builder
```

### Manual SSH Access

Connect to the builder VM:
```bash
sudo ssh -i /etc/nix/builder_ed25519 builder@localhost -p 31022
```

## Configuration

The builder is enabled by default in `nix/modules/darwin/linux-builder.nix`:

```nix
services.linux-builder-custom = {
  enable = true;  # Can be disabled if needed
};
```

To disable the builder, set this to `false` in your host configuration.

## Logs

Builder logs are stored at:
- Standard output: `~/Library/Logs/linux-builder.out`
- Standard error: `~/Library/Logs/linux-builder.err`

View recent logs:
```bash
tail -f ~/Library/Logs/linux-builder.err
tail -f ~/Library/Logs/linux-builder.out
```

## Troubleshooting

### Builder Not Running
1. Check launchd service: `launchctl list | grep linux-builder`
2. Check logs: `just logs-builder`
3. Restart: `just restart-builder`

### SSH Connection Failed
1. Ensure SSH keys exist: `ls -la /etc/nix/builder_ed25519`
2. Check VM is listening: `nc -zv localhost 31022`
3. Verify machines config: `cat /etc/nix/machines`

### Build Failures
1. Check available disk space in VM
2. Ensure network connectivity in VM
3. Verify Nix daemon can access the builder

## Technical Details

### VM Specifications
- Architecture: aarch64 (native on Apple Silicon)
- Memory: 8GB (configurable)
- Disk: 40GB (configurable)
- CPU cores: 6 (configurable)

### Integration with Determinate Nix
Since Determinate Nix manages `/etc/nix/nix.conf` directly and requires `nix.enable = false`, we:
1. Use a custom module instead of the built-in `nix.linux-builder`
2. Manage `/etc/nix/machines` through `environment.etc`
3. Run the VM through a user launchd agent

### Future Enhancements
- [ ] x86_64 Linux builder support (currently defined but disabled)
- [ ] Configurable VM resources through options
- [ ] Multiple builder VMs for parallel builds
- [ ] Persistent VM storage option (currently ephemeral)

## Related Files
- Module: `nix/modules/darwin/linux-builder.nix`
- SSH config: `nix/modules/darwin-base.nix`
- Host config: `hosts/wikigen-mac.nix`
- Justfile: Contains builder management commands