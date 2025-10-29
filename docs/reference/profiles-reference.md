# Profiles Reference

Complete reference for all available profiles in this Nix configuration.

> **Note for AI agents**: Always verify profile contents by reading the actual files in `nix/profiles/`. This document may lag behind code changes. When in doubt, check the source: `nix/profiles/<profile-name>.nix`

---

## Overview

Profiles are composable feature bundles that group related packages and configuration. They live in `nix/profiles/` and can be imported into host or home-manager configurations.

**Key characteristics**:
- Self-contained feature sets
- Cross-platform when possible
- No configuration options (use modules for that)
- Pure package installation + minimal config

---

## Available Profiles

### System Profiles

These are imported at the system level in `flake.nix` or `hosts/*.nix`.

#### `cloud-cli.nix`

**Purpose**: Cloud and infrastructure CLI tools
**Location**: `nix/profiles/cloud-cli.nix`
**Platform**: All platforms

**Packages**:
- `awscli2` - AWS Command Line Interface
- `terraform` - Infrastructure as Code tool
- `kubectl` - Kubernetes control plane client
- `skopeo` - Container image operations (daemonless)
- `dive` - Docker/OCI image layer explorer

**Usage**:
```nix
imports = [ ./nix/profiles/cloud-cli.nix ];
```

**Use Cases**:
- Cloud infrastructure management
- Kubernetes administration
- Container operations without Docker daemon
- Infrastructure as Code deployments

---

#### `developer.nix`

**Purpose**: General development utilities
**Location**: `nix/profiles/developer.nix`
**Platform**: All platforms

**Packages**:
- `jq` - JSON processor and query tool
- `yq` - YAML processor (like jq for YAML)
- `tree` - Directory structure visualization
- `just` - Command runner (make alternative)
- `uv` - Fast Python package installer
- `ffmpeg` - Media processing toolkit
- `foundry` - Ethereum development framework (forge, cast, anvil, chisel)

**Usage**:
```nix
imports = [ ./nix/profiles/developer.nix ];
```

**Use Cases**:
- Data processing (JSON/YAML manipulation)
- Command automation
- Python development
- Media file conversion
- Blockchain/smart contract development

---

#### `nix-builder.nix`

**Purpose**: Remote NixOS builder configuration
**Location**: `nix/profiles/nix-builder.nix`
**Platform**: System-level (usually macOS hosts)

**What it does**:
- Configures Nix to use EC2 remote builder
- Sets up distributed builds for x86_64-linux
- Optimizes for large builds with aggressive GC
- Configures binary cache

**Configuration**:
- Remote builder on EC2 (x86_64-linux platform)
- Supports big-parallel builds
- KVM feature support
- Binary cache via nix-serve

**Usage**:
```nix
imports = [ ./nix/profiles/nix-builder.nix ];
```

**Prerequisites**:
- EC2 builder instance deployed (see `docs/guides/deployment/builder.md`)
- SSH keys configured
- Network access to builder

**Use Cases**:
- Building Linux packages from macOS
- Offloading heavy builds to cloud
- Cross-platform compilation

**Note**: This profile expects certain configuration values. Check the file for required settings.

---

#### `matrix-server.nix`

**Purpose**: Matrix homeserver (Synapse) deployment
**Location**: `nix/profiles/matrix-server.nix`
**Platform**: NixOS (EC2/cloud)

**What it configures**:
- Synapse Matrix homeserver
- PostgreSQL database
- TURN server (Coturn) for voice/video
- nginx reverse proxy
- SSL/TLS with ACME (Let's Encrypt)

**Services**:
- `matrix-synapse` - Matrix homeserver on port 8008
- `postgresql` - Database backend
- `coturn` - TURN/STUN server for WebRTC
- `nginx` - Reverse proxy with SSL termination

**Usage**:
```nix
imports = [ ./nix/profiles/matrix-server.nix ];

# Required configuration
services.matrix-synapse.settings.server_name = "matrix.example.com";
```

**Prerequisites**:
- Domain name with DNS configured
- Port 80, 443, 3478, 5349 open
- SSL certificate (ACME auto-provisions)

**Use Cases**:
- Self-hosted Matrix homeserver
- Secure team communication
- Federation with other Matrix servers

**Note**: This is a NixOS-only profile. See `docs/future/matrix.md` for declarative management details.

---

#### `matrix-server-declarative.nix`

**Purpose**: Fully declarative Matrix server configuration
**Location**: `nix/profiles/matrix-server-declarative.nix`
**Platform**: NixOS (EC2/cloud)

**Difference from matrix-server.nix**:
- Declaratively manages rooms, users, and settings
- Uses `matrix-synapse-tools` for admin operations
- Idempotent configuration management
- State stored in Git

**Additional features**:
- Declarative room creation
- User management
- Federation settings
- Media repository configuration

**Usage**:
```nix
imports = [ ./nix/profiles/matrix-server-declarative.nix ];

# Declarative room config
services.matrix-synapse-declarative.rooms = [
  {
    name = "general";
    topic = "General discussion";
    alias = "#general:matrix.example.com";
  }
];
```

**Use Cases**:
- GitOps for Matrix infrastructure
- Reproducible server configuration
- Auditable user/room management

---

### Home Manager Profiles

These are imported in `home/users/*.nix` for user-level configuration.

#### `hardware-security.nix`

**Purpose**: Ledger hardware wallet integration
**Location**: `nix/profiles/hardware-security.nix`
**Platform**: macOS, Linux (Home Manager)

**Packages**:
- `ledger-ssh-agent` - SSH agent using Ledger
- `ledger-agent` - GPG agent using Ledger

**Services configured**:
- `gpg-agent` with SSH support
- `pinentry-mac` (macOS) or `pinentry-curses` (Linux)
- GPG homedir: `~/.gnupg-ledger`
- SSH socket integration

**Usage**:
```nix
# In home/users/yourname.nix
imports = [ ../../nix/profiles/hardware-security.nix ];
```

**Features**:
- Git commit signing with Ledger GPG key
- SSH authentication using Ledger
- SOPS secrets decryption with hardware key
- Physical button confirmation for all operations

**Prerequisites**:
- Ledger Nano S/X with OpenPGP app installed
- GPG key generated on Ledger
- See `docs/guides/hardware-security/ledger-setup.md`

**Use Cases**:
- Hardware-backed SSH keys
- GPG signing without key exposure
- Zero-trust secret management

**Note**: This is a Home Manager module, not a system-level profile.

---

## Creating New Profiles

### Simple Profile Template

```nix
# nix/profiles/my-profile.nix
{ config, pkgs, lib, ... }:
{
  # System packages (if system-level profile)
  environment.systemPackages = with pkgs; [
    package1
    package2
  ];

  # Optional: minimal configuration
  programs.myapp.enable = lib.mkDefault true;
}
```

### Profile Naming Conventions

- Use descriptive names: `cloud-cli`, not `cloud`
- Hyphenate multi-word names: `hardware-security`, not `hardwaresecurity`
- Suffix platform if needed: `linux-builder`, `darwin-specific`

### Profile Design Principles

1. **Single Responsibility**: One clear purpose (cloud tools, security, etc.)
2. **No Configuration**: Avoid complex options (use modules instead)
3. **Platform-Aware**: Use `lib.optionals stdenv.isDarwin` for platform-specific packages
4. **Composable**: Should work alongside other profiles without conflicts

---

## Profile vs Module Decision Matrix

| Use Profile When... | Use Module When... |
|---------------------|-------------------|
| Installing related packages | Need configuration options |
| No user interaction needed | Users should customize behavior |
| Simple, opinionated setup | Complex, conditional logic |
| Grouping 3+ related tools | Managing system services |

**Example**:
- ✅ Profile: Bundle kubectl, helm, k9s (Kubernetes tools)
- ✅ Module: Kubernetes cluster with configurable options

---

## Importing Profiles

### System-Level (Darwin/NixOS)

```nix
# In flake.nix darwinConfigurations
darwinConfigurations.my-mac = darwin.lib.darwinSystem {
  modules = [
    ./nix/profiles/cloud-cli.nix
    ./nix/profiles/developer.nix
    # ... other modules
  ];
};
```

### Home Manager

```nix
# In home/users/yourname.nix
{ config, pkgs, ... }:
{
  imports = [
    ../../nix/profiles/hardware-security.nix
  ];
}
```

### Host-Specific

```nix
# In hosts/your-mac.nix
{ config, pkgs, ... }:
{
  imports = [
    ../nix/profiles/cloud-cli.nix
  ];
}
```

---

## Profile Location Reference

```
nix/profiles/
├── cloud-cli.nix                # Cloud & infrastructure CLIs
├── developer.nix                # Development utilities
├── hardware-security.nix        # Ledger integration (Home Manager)
├── nix-builder.nix              # Remote builder configuration
├── matrix-server.nix            # Matrix homeserver (NixOS)
└── matrix-server-declarative.nix # Declarative Matrix (NixOS)
```

---

## Migration Notes

### If Upgrading from Monolithic Config

Old approach (everything in one file):
```nix
environment.systemPackages = [
  awscli kubectl terraform  # Cloud tools
  jq yq tree just          # Dev tools
  ledger-agent             # Security
];
```

New approach (profiles):
```nix
imports = [
  ./nix/profiles/cloud-cli.nix
  ./nix/profiles/developer.nix
];

home-manager.users.you = {
  imports = [ ./nix/profiles/hardware-security.nix ];
};
```

**Benefits**:
- Clear separation of concerns
- Reusable across hosts
- Easier to enable/disable feature sets

---

## Troubleshooting

### Profile Not Found

**Error**: `file 'nix/profiles/xyz.nix' was not found`

**Solution**: Check file exists and import path is correct:
```bash
ls nix/profiles/
# Verify file exists

# Correct import path
imports = [ ./nix/profiles/xyz.nix ];  # From flake.nix
imports = [ ../nix/profiles/xyz.nix ]; # From hosts/
imports = [ ../../nix/profiles/xyz.nix ]; # From home/users/
```

### Package Conflicts

**Error**: `collision between X and Y`

**Solution**: Check if package is defined in multiple profiles or host config. Remove from one location.

### Platform-Specific Issues

**Error**: Package not available on platform

**Solution**: Add platform guard:
```nix
environment.systemPackages = with pkgs;
  [ common-package ]
  ++ lib.optionals stdenv.isDarwin [ mac-only ]
  ++ lib.optionals stdenv.isLinux [ linux-only ];
```

---

## Related Documentation

- [Creating Profiles Guide](../guides/development/creating-profiles.md) - How to create profiles
- [Structure Guide](../architecture/structure.md) - Where profiles fit in architecture
- [Modules Reference](./modules-reference.md) - When to use modules instead

---

## External References

- [Home Manager Options](https://nix-community.github.io/home-manager/options.xhtml)
- [Nixpkgs Package Search](https://search.nixos.org/packages)
- [NixOS Options Search](https://search.nixos.org/options)

---

**Last Updated**: 2025-10-29
**Profiles Documented**: 6 (3 system, 2 NixOS, 1 Home Manager)
