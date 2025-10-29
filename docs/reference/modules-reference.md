# Modules Reference

Complete reference for all base modules in this Nix configuration.

> **Note for AI agents**: Modules define configuration with options. Always check actual module files in `nix/modules/` for current implementation. Profiles are simpler package bundles - see `profiles-reference.md` for those.

---

## Overview

Modules are the building blocks of system configuration. Unlike profiles (which just install packages), modules can:
- Define configuration options
- Provide conditional logic
- Configure system services
- Set platform-specific behavior

**Module locations**:
```
nix/modules/
├── common.nix          # Cross-platform base
├── darwin-base.nix     # macOS fundamentals
├── linux-base.nix      # NixOS fundamentals
├── darwin/             # macOS-specific modules
├── cloud/              # Cloud platform modules
└── secrets/            # Secrets management
```

---

## Base Modules

### `common.nix`

**Purpose**: Cross-platform configuration shared by all systems
**Location**: `nix/modules/common.nix`
**Platform**: All (Darwin, NixOS, Cloud)

**What it configures**:

1. **Nix Settings**:
   ```nix
   nix.settings = {
     experimental-features = [ "nix-command" "flakes" ];
     warn-dirty = false;
     trusted-users = [ "root" "@admin" ];
   };
   ```

2. **Binary Caches**:
   - `cache.nixos.org` - Official Nix cache
   - Trusted public keys for cache verification

3. **Garbage Collection**:
   - Automatic GC if `nix.enable = true`
   - Deletes generations older than 14 days
   - **Note**: Determinate Nix users (nix.enable = false) should configure GC separately

4. **Common Packages**:
   - `git` - Version control
   - `vim` - Text editor
   - `curl` - HTTP client
   - `wget` - File downloader

5. **Environment Variables**:
   - `EDITOR = "vim"`
   - `PAGER = "less -SR"`

**Usage**:
```nix
imports = [ ./nix/modules/common.nix ];
```

**Always imported**: This should be the first import in every system configuration.

---

### `darwin-base.nix`

**Purpose**: macOS system fundamentals
**Location**: `nix/modules/darwin-base.nix`
**Platform**: macOS (Darwin) only

**What it configures**:

1. **System State**:
   ```nix
   system.stateVersion = 5;
   ```

2. **Nix Configuration**:
   ```nix
   nix.enable = false;  # Using Determinate Nix
   nixpkgs.config.allowUnfree = true;
   nixpkgs.config.allowUnsupportedSystem = true;
   ```

3. **Shell Setup**:
   - Enables zsh by default
   - Adds Homebrew to PATH automatically
   ```nix
   programs.zsh.enable = true;
   programs.zsh.shellInit = ''
     eval "$(/opt/homebrew/bin/brew shellenv)"
   '';
   ```

4. **macOS System Defaults**:
   - **Global**:
     - Show all file extensions
     - Fast key repeat (InitialKeyRepeat = 14, KeyRepeat = 1)
   - **Dock**:
     - Auto-hide enabled
     - Hide recent applications
   - **Finder**:
     - Show all extensions
     - Disable extension change warning

**Usage**:
```nix
imports = [
  ./nix/modules/common.nix
  ./nix/modules/darwin-base.nix
];
```

**Customization**:
Override defaults in your host config:
```nix
system.defaults.dock.orientation = "left";  # Change dock position
system.defaults.NSGlobalDomain.KeyRepeat = 2;  # Slower key repeat
```

**See Also**: [nix-darwin options](https://daiderd.com/nix-darwin/manual/index.html#sec-options)

---

### `linux-base.nix`

**Purpose**: NixOS system fundamentals
**Location**: `nix/modules/linux-base.nix`
**Platform**: NixOS (Linux) only

**What it configures**:

1. **System State**:
   ```nix
   system.stateVersion = "24.05";
   ```

2. **Nix Configuration**:
   - Enables flakes
   - Uses nixpkgs from flake inputs

3. **Base Packages**:
   - vim, git, curl, wget (same as common.nix)

4. **SSH Server**:
   ```nix
   services.openssh = {
     enable = lib.mkDefault true;  # Can be disabled
     settings = {
       PasswordAuthentication = lib.mkDefault false;
       KbdInteractiveAuthentication = lib.mkDefault false;
     };
   };
   ```

5. **Firewall**:
   ```nix
   networking.firewall.enable = lib.mkDefault true;
   ```

**Usage**:
```nix
imports = [
  ./nix/modules/common.nix
  ./nix/modules/linux-base.nix
];
```

**Note**: Use `lib.mkDefault` to allow overrides in host configs.

---

## Darwin-Specific Modules

### `darwin/homebrew.nix`

**Purpose**: Homebrew package management for macOS
**Location**: `nix/modules/darwin/homebrew.nix`
**Platform**: macOS only

**What it manages**:

```nix
homebrew = {
  enable = true;

  # Formulae (CLI tools)
  brews = [
    "colima"      # Docker environment
    "docker"      # Docker CLI
  ];

  # Casks (GUI applications)
  casks = [
    "ledger-live" # Ledger wallet management
  ];

  # Cleanup strategy
  onActivation.cleanup = "zap";  # Remove unlisted packages
};
```

**Why Homebrew**:
- GUI apps not in nixpkgs (Ledger Live)
- Better integration for some macOS tools
- Complementary to Nix

**Usage**:
```nix
imports = [ ./nix/modules/darwin/homebrew.nix ];
```

**Customization**:
Add packages in your host config:
```nix
homebrew.casks = [ "visual-studio-code" "firefox" ];
homebrew.brews = [ "postgresql@14" ];
```

---

### `darwin/colima.nix`

**Purpose**: Declarative Colima (Docker Desktop alternative) configuration
**Location**: `nix/modules/darwin/colima.nix`
**Platform**: macOS only

**What it configures**:
- Colima VM with configurable resources
- Docker socket compatibility
- Auto-start on login via launchd
- Configuration file management

**Features**:
- CPU, memory, disk allocation
- Kubernetes support (optional)
- VirtioFS for file sharing
- Rosetta emulation (Apple Silicon)

**Usage**:
```nix
imports = [ ./nix/modules/darwin/colima.nix ];

# Customize resources
colima.cpu = 4;
colima.memory = 8;
colima.disk = 100;
```

**Note**: Check actual file for available options and current implementation.

---

### `darwin/linux-builder.nix`

**Purpose**: Local Linux builder VM for cross-compilation
**Location**: `nix/modules/darwin/linux-builder.nix`
**Platform**: macOS only

**What it provides**:
- Declarative NixOS VM running on macOS
- Builds x86_64-linux and aarch64-linux packages
- SSH-based remote builds
- Automatic launchd service

**Configuration**:
- Runs on port 31022
- Uses SSH key from configuration
- Auto-starts on login
- Configured as Nix builder machine

**Usage**:
```nix
imports = [ ./nix/modules/darwin/linux-builder.nix ];
```

**See**: `docs/troubleshooting/linux-builder-setup-issues.md` for setup details.

---

### `darwin/ec2-builder.nix`

**Purpose**: Remote AWS EC2 builder integration
**Location**: `nix/modules/darwin/ec2-builder.nix`
**Platform**: macOS (client-side configuration)

**What it configures**:

1. **SOPS Secrets**:
   - SSH private key: `/etc/nix/ec2_builder_ed25519`
   - Builder user and address from secrets

2. **Nix Machines File**:
   ```
   ec2-builder x86_64-linux,aarch64-linux /etc/nix/ec2_builder_ed25519 1 1 big-parallel,benchmark,kvm - -
   ```

3. **SSH Configuration**:
   - Auto-generated from SOPS secrets
   - Compression enabled
   - KeepAlive settings

4. **Builder Settings**:
   ```nix
   builders-use-substitutes = true
   ```

**Prerequisites**:
- EC2 builder instance deployed
- SOPS configured with KMS
- Secrets file with builder credentials

**Usage**:
```nix
imports = [
  ./nix/modules/secrets/sops.nix
  ./nix/modules/darwin/ec2-builder.nix
];

# Requires SOPS secrets:
# sops.secrets."ec2-build/ssh_private_key" = {};
# sops.secrets."ec2-build/user" = {};
# sops.secrets."ec2-build/address" = {};
```

**See**: `docs/guides/deployment/builder.md` for complete setup.

---

## Cloud Modules

### `cloud/ec2-base.nix`

**Purpose**: AWS EC2 instance base configuration
**Location**: `nix/modules/cloud/ec2-base.nix`
**Platform**: NixOS (EC2)

**What it configures**:

1. **Boot Configuration**:
   - Grows root partition on boot
   - Console output to serial (for EC2 console)
   - EXT4 filesystem with auto-resize

2. **Cloud Integration**:
   - cloud-init enabled
   - Predictable network interfaces disabled (uses eth0)
   - EC2 metadata service access

3. **Optimizations**:
   - Minimal packages (no documentation)
   - Firmware updates disabled

**Usage**:
```nix
imports = [
  ./nix/modules/common.nix
  ./nix/modules/linux-base.nix
  ./nix/modules/cloud/ec2-base.nix
];
```

**Build AMI**:
```bash
nix build .#ec2-image
nix build .#ec2-builder-image
nix build .#ec2-matrix-image
```

**See**: `docs/guides/deployment/cloud.md` for deployment.

---

### `cloud/gce-base.nix`

**Purpose**: Google Cloud GCE instance base configuration
**Location**: `nix/modules/cloud/gce-base.nix`
**Platform**: NixOS (GCE)

**Similar to EC2 base but includes**:
- GCE-specific guest agent
- Metadata service integration
- Google Cloud SDK (optional)

**Usage**:
```nix
imports = [
  ./nix/modules/common.nix
  ./nix/modules/linux-base.nix
  ./nix/modules/cloud/gce-base.nix
];
```

**Note**: Check actual file for GCE-specific configurations.

---

## Secrets Modules

### `secrets/sops.nix`

**Purpose**: SOPS secrets management integration
**Location**: `nix/modules/secrets/sops.nix`
**Platform**: All (but primarily NixOS)

**What it provides**:
- Integration with sops-nix
- Ledger GPG-based encryption
- KMS integration for cloud deployments
- Secret file management

**Configuration example**:
```nix
imports = [ ./nix/modules/secrets/sops.nix ];

# Use secrets
sops.secrets."myapp/api-key" = {
  mode = "0400";
  owner = "myapp";
};

# Reference in config
services.myapp.apiKeyFile = config.sops.secrets."myapp/api-key".path;
```

**See**: `docs/guides/secrets-management/sops.md` for complete guide.

**Note**: Requires `.sops.yaml` configuration and GPG/age keys.

---

## Module Import Order

**Correct order** (from flake.nix or host config):

```nix
imports = [
  # 1. Cross-platform base
  ./nix/modules/common.nix

  # 2. Platform base
  ./nix/modules/darwin-base.nix  # or linux-base.nix

  # 3. Platform-specific modules
  ./nix/modules/darwin/homebrew.nix
  ./nix/modules/darwin/colima.nix

  # 4. Cloud modules (if applicable)
  ./nix/modules/cloud/ec2-base.nix

  # 5. Secrets management
  ./nix/modules/secrets/sops.nix

  # 6. Profiles
  ./nix/profiles/cloud-cli.nix
  ./nix/profiles/developer.nix

  # 7. Host-specific config
  ./hosts/your-mac.nix
];
```

**Why order matters**:
- Later imports can override earlier ones
- Dependencies must be loaded first
- Home Manager should be last

---

## Module vs Profile Decision

| Use Module When... | Use Profile When... |
|-------------------|---------------------|
| Need configuration options | Just installing packages |
| Complex conditional logic | Simple package bundle |
| Managing services | Grouping related tools |
| Platform-specific behavior | Opinionated defaults |

**Examples**:
- ✅ Module: `darwin/homebrew.nix` (manages Homebrew with options)
- ✅ Profile: `cloud-cli.nix` (installs AWS, kubectl, terraform)

---

## Creating Custom Modules

### Basic Module Template

```nix
# nix/modules/mymodule.nix
{ config, lib, pkgs, ... }:

with lib;

{
  options.mymodule = {
    enable = mkEnableOption "my custom module";

    setting = mkOption {
      type = types.str;
      default = "default value";
      description = "A custom setting";
    };
  };

  config = mkIf config.mymodule.enable {
    environment.systemPackages = [ pkgs.mypackage ];

    # Additional configuration
    programs.myapp = {
      enable = true;
      config = config.mymodule.setting;
    };
  };
}
```

### Platform-Specific Module

```nix
{ config, lib, pkgs, ... }:

{
  config = {
    # Darwin-specific
    system.defaults = lib.mkIf pkgs.stdenv.isDarwin {
      # macOS settings
    };

    # Linux-specific
    services.myservice = lib.mkIf pkgs.stdenv.isLinux {
      enable = true;
    };
  };
}
```

---

## Troubleshooting

### Module Not Found

**Error**: `file 'nix/modules/xyz.nix' was not found`

**Solution**: Check import path relative to where you're importing:
- From `flake.nix`: `./nix/modules/xyz.nix`
- From `hosts/`: `../nix/modules/xyz.nix`
- From `nix/modules/darwin/`: `../common.nix`

### Option Conflicts

**Error**: `The option xyz is defined multiple times`

**Solution**: Use `lib.mkDefault`, `lib.mkForce`, or `lib.mkOverride`:
```nix
setting = lib.mkDefault "value";  # Can be overridden
setting = lib.mkForce "value";    # Takes precedence
```

### Conditional Not Working

**Error**: Module loaded but config not applied

**Solution**: Check condition:
```nix
# Debug condition evaluation
nix eval .#darwinConfigurations.hostname.config.mymodule.enable

# Common issues:
config = mkIf config.mymodule.enable { };  # Correct
config = mkIf mymodule.enable { };         # Wrong - missing config.
```

---

## Related Documentation

- [Profiles Reference](./profiles-reference.md) - When to use profiles instead
- [Creating Modules Guide](../guides/development/creating-modules.md) - Step-by-step module creation
- [Structure Guide](../architecture/structure.md) - Overall architecture
- [NixOS Module System](https://nixos.org/manual/nixos/stable/#sec-writing-modules) - Official docs

---

## External Resources

- [nix-darwin Options](https://daiderd.com/nix-darwin/manual/index.html#sec-options)
- [NixOS Options Search](https://search.nixos.org/options)
- [NixOS Module Mega Tutorial](https://nixos.wiki/wiki/Module)

---

**Last Updated**: 2025-10-29
**Modules Documented**: 11 (3 base, 5 darwin, 2 cloud, 1 secrets)

**Note for future maintainers**: Keep this doc in sync when adding/modifying modules. Include code snippets from actual files to ensure accuracy.
