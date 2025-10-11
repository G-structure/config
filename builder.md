# Linux Builder Documentation

## Overview

This project uses **Determinate Nix's native Linux builder**, which provides seamless Linux package building on macOS using the built-in Virtualization framework. Both aarch64-linux and x86_64-linux targets are supported with zero configuration.

## Key Features

- **No configuration required** - Works out of the box with Determinate Nix
- **Native performance** - Uses macOS Virtualization framework
- **Multi-architecture** - Supports both ARM64 and x86-64 Linux builds
- **Automatic** - No VMs to manage, no SSH keys to configure

## Usage

### Building Linux Packages

Build an ARM64 Linux package:
```bash
nix build nixpkgs#legacyPackages.aarch64-linux.hello
```

Build an x86-64 Linux package:
```bash
nix build nixpkgs#legacyPackages.x86_64-linux.hello
```

Build a specific package from a flake:
```bash
nix build .#packages.aarch64-linux.myPackage
nix build .#packages.x86_64-linux.myPackage
```

### Building Docker Images

Since Docker images are Linux-based, you can build them directly:
```bash
nix build .#dockerImages.myImage
```

### Building NixOS Systems

Build NixOS configurations for deployment:
```bash
nix build .#nixosConfigurations.myServer.config.system.build.toplevel
```

## How It Works

Determinate Nix includes a daemon (Determinate Nixd) that automatically handles Linux builds on macOS. When you request a Linux build:

1. The daemon detects the Linux system requirement
2. It spins up a lightweight VM using macOS's Virtualization framework
3. The build runs inside the VM
4. Results are copied back to your Nix store
5. The VM is automatically managed (started/stopped as needed)

## Performance

- **aarch64-linux**: Native performance on Apple Silicon (no emulation)
- **x86_64-linux**: Uses Rosetta 2 for translation (good performance)

## Requirements

- macOS 13+ (Ventura or later)
- Determinate Nix 3.8.4 or later
- Access to the native Linux builder feature (gradually rolling out)

## Comparison with Previous Approach

### Before (Custom VM Management)
- Required manual VM configuration
- Managed SSH keys and launchd services
- Separate VMs for each architecture
- Complex module configuration

### Now (Native Determinate Builder)
- Zero configuration
- Automatic VM management
- Single solution for both architectures
- Just works™

## Troubleshooting

### Feature Not Available

If builds fail with "required system not available", you may need to:
1. Update Determinate Nix: `determinate-nix update`
2. Contact support@determinate.systems to request access
3. Include your FlakeHub username in the request

### Checking Status

Verify the builder is working:
```bash
# Test ARM64 Linux
nix build nixpkgs#legacyPackages.aarch64-linux.hello
file result/bin/hello  # Should show "ARM aarch64"

# Test x86-64 Linux
nix build nixpkgs#legacyPackages.x86_64-linux.hello
file result/bin/hello  # Should show "x86-64"
```

### Performance Tips

- Use `--jobs` to control parallelism
- The VM automatically scales based on available resources
- Builds are cached in the Nix store (subsequent builds are instant)

## Migration Notes

This configuration previously used a custom linux-builder module (`nix/modules/darwin/linux-builder.nix`). That module is now simplified to just a comment explaining that Determinate Nix handles this natively.

The following were removed as they're no longer needed:
- Custom launchd services for VMs
- SSH configuration in `/etc/nix/machines`
- Manual VM management in the flake

## Related Links

- [Determinate Nix Documentation](https://docs.determinate.systems/determinate-nix#linux-builder)
- [macOS Virtualization Framework](https://developer.apple.com/documentation/virtualization)
- [Nix Cross Compilation](https://nixos.org/manual/nixpkgs/stable/#chap-cross)