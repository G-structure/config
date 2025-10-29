# AI Agent Quick Reference Guide

**Purpose**: Help AI agents efficiently navigate and work with this Nix configuration repository.

**Last Updated**: 2025-10-29

---

## Quick Facts

- **Type**: Modular Nix/nix-darwin configuration
- **Platforms**: macOS (primary), NixOS (EC2/cloud), Infrastructure as Code
- **Package Manager**: Nix with flakes, Homebrew (macOS GUI apps)
- **Secrets**: SOPS with Ledger GPG or AWS KMS
- **Infrastructure**: Terraform via Terranix (AWS)

---

## File Locations (Most Important First)

### Configuration Entry Points
```
flake.nix                           # START HERE - Main entry point, all outputs
CLAUDE.md                           # Quick setup commands and architecture overview
nix/modules/common.nix              # Cross-platform base configuration
nix/modules/darwin-base.nix         # macOS base settings
hosts/wikigen-mac.nix               # Example host configuration
```

### Where to Find Things

| What You Need | Where to Look |
|---------------|---------------|
| **Profiles (package bundles)** | `nix/profiles/` - Read profiles-reference.md first |
| **Base modules** | `nix/modules/` - Read modules-reference.md first |
| **Infrastructure code** | `nix/infra/aws/` - Read aws-infrastructure.md first |
| **Custom packages** | `nix/packages/` and `nix/overlays/` |
| **Hosts** | `hosts/*.nix` |
| **User configs** | `home/users/*.nix` |
| **Secrets** | `nix/secrets/*.yaml` (encrypted) |
| **Documentation** | `docs/` (YOU ARE HERE) |

---

## Critical Documentation to Read

### Before Making Changes
1. **docs/reference/modules-reference.md** - What each module does
2. **docs/reference/profiles-reference.md** - Available package bundles
3. **docs/architecture/structure.md** - How everything fits together

### For Specific Tasks
| Task | Documentation |
|------|---------------|
| Add packages | docs/guides/development/adding-packages.md |
| Create profile | docs/guides/development/creating-profiles.md |
| Add AWS resource | docs/guides/infrastructure/extending-infrastructure.md |
| Setup secrets | docs/guides/secrets-management/sops.md |
| Deploy builder | docs/guides/deployment/builder.md |

---

## Architecture Quick Reference

### Layered Structure
```
flake.nix (entry point)
    ↓
├── Modules (nix/modules/)    # Base configuration with options
│   ├── common.nix            # All platforms
│   ├── darwin-base.nix       # macOS only
│   ├── linux-base.nix        # NixOS only
│   ├── darwin/*              # macOS-specific (homebrew, colima, builders)
│   ├── cloud/*               # Cloud platforms (ec2-base, gce-base)
│   └── secrets/*             # SOPS integration
│
├── Profiles (nix/profiles/)  # Package bundles (no options)
│   ├── cloud-cli.nix         # AWS, kubectl, terraform
│   ├── developer.nix         # jq, yq, just, foundry, etc
│   ├── hardware-security.nix # Ledger integration
│   ├── nix-builder.nix       # Remote builder config
│   └── matrix-server*.nix    # Matrix homeserver
│
├── Packages (nix/packages/)  # Custom package definitions
│   └── ai-clis.nix          # npm CLI bundle
│
├── Overlays (nix/overlays/) # Package customizations
│   ├── ledger-agent.nix     # Custom Ledger agent build
│   └── ledger-ssh-agent.nix # Ledger SSH agent
│
├── Infrastructure (nix/infra/) # Terraform/Terranix
│   ├── aws/foundation/      # VPC, subnets, DNS
│   ├── aws/shared/          # KMS, S3, ECR
│   ├── aws/services/        # Builder, Matrix, partners
│   └── lib/                 # Helper functions
│
├── Hosts (hosts/)           # Machine-specific configs
│   └── wikigen-mac.nix      # Example macOS host
│
└── Home (home/users/)       # User-level configs
    └── wikigen.nix          # Example user config
```

### Import Order (IMPORTANT)
```nix
imports = [
  # 1. Cross-platform base
  ./nix/modules/common.nix

  # 2. Platform base (darwin-base OR linux-base)
  ./nix/modules/darwin-base.nix

  # 3. Platform-specific modules
  ./nix/modules/darwin/homebrew.nix

  # 4. Cloud modules (if applicable)
  # ./nix/modules/cloud/ec2-base.nix

  # 5. Secrets
  ./nix/modules/secrets/sops.nix

  # 6. Profiles
  ./nix/profiles/cloud-cli.nix
  ./nix/profiles/developer.nix

  # 7. Host-specific config
  ./hosts/your-mac.nix
];
```

---

## Common Patterns

### Module vs Profile Decision
- **Use Module** when you need configuration options, complex logic, or service management
- **Use Profile** when you just want to install related packages

### Checking What's Installed
```bash
# System packages
darwin-rebuild --list-generations
nix-store --query --requisites /run/current-system | grep -E "(bin|package)"

# View profile contents
cat nix/profiles/cloud-cli.nix
cat nix/profiles/developer.nix
```

### Verifying Against Code
**ALWAYS verify documentation against actual code**:
```bash
# Check if module exists
ls nix/modules/

# Read actual module content
cat nix/modules/darwin-base.nix

# Check if profile exists
ls nix/profiles/

# Read actual profile content
cat nix/profiles/cloud-cli.nix
```

---

## Infrastructure Layers (AWS)

The AWS infrastructure uses a layered approach:

```
Foundation Layer (foundation/*.tfstate)
    ├── networking.nix  # VPC, subnets, IGW, routing
    └── dns.nix         # Route 53 hosted zones
         ↓ (remote state references)
Shared Layer (shared/*.tfstate)
    ├── kms.nix         # KMS keys for SOPS
    └── s3-artifacts.nix # S3 buckets, ECR
         ↓ (remote state references)
Service Layer (services/*/*.tfstate)
    ├── builder/        # NixOS remote builder EC2
    ├── matrix/         # Matrix homeserver EC2
    └── cross-account/  # Partner IAM roles
```

**Key insight**: Each layer has independent Terraform state. Services reference foundation/shared outputs via remote state.

**Build commands**:
```bash
nix build .#tf-aws-foundation-network
nix build .#tf-aws-shared-kms
nix build .#tf-aws-builder-stack
nix build .#tf-aws-matrix-stack
```

**Deploy**: `cd result && terraform init && terraform apply`

---

## Key Configuration Values

### Nix Settings
- **Flakes**: Enabled by default (experimental-features)
- **Binary cache**: cache.nixos.org
- **Garbage collection**: 14 days (if nix.enable = true)
- **Determinate Nix**: Used on macOS (nix.enable = false)

### macOS Defaults
- **Key repeat**: Fast (InitialKeyRepeat=14, KeyRepeat=1)
- **Dock**: Auto-hide, no recents
- **Finder**: Show extensions, no warnings

### Profiles Included
- `cloud-cli`: awscli2, terraform, kubectl, skopeo, dive
- `developer`: jq, yq, tree, just, uv, ffmpeg, foundry

---

## Common Mistakes to Avoid

1. **Don't guess package names** - Always search first:
   ```bash
   nix search nixpkgs <package>
   ```

2. **Don't assume module exists** - Check the file:
   ```bash
   ls nix/modules/
   ```

3. **Don't forget import paths** - Relative to importing file:
   - From flake.nix: `./nix/modules/common.nix`
   - From hosts/: `../nix/modules/common.nix`

4. **Don't skip lib.mkDefault** - Use it in modules to allow overrides:
   ```nix
   setting = lib.mkDefault "value";
   ```

5. **Don't forget platform guards** - Use for platform-specific packages:
   ```nix
   ++ lib.optionals stdenv.isDarwin [ pinentry_mac ]
   ++ lib.optionals stdenv.isLinux [ pinentry-curses ]
   ```

---

## Quick Commands Reference

### System Management
```bash
# Apply changes
darwin-rebuild switch --flake .#hostname

# Test build
darwin-rebuild build --flake .#hostname

# View diff
nix store diff-closures /run/current-system ./result
```

### Infrastructure
```bash
# Build infra
nix build .#tf-aws-builder-stack

# Deploy
cd result && terraform init && terraform apply

# Build AMI
nix build .#ec2-builder-image
```

### Secrets
```bash
export GNUPGHOME=~/.gnupg-ledger
sops nix/secrets/secrets.yaml
```

---

## File Naming Conventions

- **Modules**: `kebab-case.nix` (e.g., `darwin-base.nix`)
- **Profiles**: `kebab-case.nix` (e.g., `cloud-cli.nix`)
- **Hosts**: `hostname.nix` (e.g., `wikigen-mac.nix`)
- **Infrastructure**: `kebab-case.nix` (e.g., `security-group.nix`)

---

## Testing Changes

### Before Committing
1. **Syntax check**: `nix flake check`
2. **Build test**: `darwin-rebuild build --flake .#hostname`
3. **View changes**: `nix store diff-closures /run/current-system ./result`
4. **Apply**: `darwin-rebuild switch --flake .#hostname`

### Infrastructure Changes
1. **Build**: `nix build .#tf-aws-*`
2. **Plan**: `cd result && terraform plan`
3. **Review**: Check plan output carefully
4. **Apply**: `terraform apply` (if plan looks good)

---

## Finding Information

### "Where is X configured?"
1. Search docs: `grep -r "X" docs/`
2. Search code: `grep -r "X" nix/`
3. Check flake: `cat flake.nix | grep -A5 -B5 "X"`

### "What does this module do?"
1. Read the module file directly
2. Check `docs/reference/modules-reference.md`
3. Search for imports of that module

### "Is this documented?"
1. Check `docs/README.md` table of contents
2. Search: `find docs -name "*.md" -exec grep -l "topic" {} \;`
3. If not documented, document it!

---

## For Future Agents

### When Updating This Repo

1. **Always read the actual code** - Don't trust docs blindly
2. **Update docs when code changes** - Keep them in sync
3. **Add helpful notes** - Like this guide!
4. **Test before committing** - Use `darwin-rebuild build`
5. **Cross-reference** - Link related docs together

### Documentation Standards

- **Code snippets**: Include actual code from files
- **File locations**: Use full paths from repo root
- **Agent notes**: Add "Note for AI agents:" sections
- **Verification steps**: Include commands to verify docs match code
- **Last updated dates**: Update at top of documents

### Contributing Pattern

```bash
# 1. Make changes
edit nix/profiles/my-profile.nix

# 2. Update docs
edit docs/reference/profiles-reference.md

# 3. Test build
darwin-rebuild build --flake .#hostname

# 4. Commit both
git add nix/profiles/my-profile.nix docs/reference/profiles-reference.md
git commit -m "Add my-profile with X, Y, Z packages"
```

---

## External Resources

- [Nixpkgs Manual](https://nixos.org/manual/nixpkgs/stable/)
- [NixOS Options Search](https://search.nixos.org/options)
- [nix-darwin Options](https://daiderd.com/nix-darwin/manual/index.html#sec-options)
- [Home Manager Options](https://nix-community.github.io/home-manager/options.xhtml)
- [Terranix Documentation](https://terranix.org/)

---

## Emergency Rollback

If something breaks:
```bash
# List generations
darwin-rebuild --list-generations

# Rollback to previous
darwin-rebuild switch --rollback

# Switch to specific generation
darwin-rebuild switch --switch-generation 5
```

---

**Remember**: This is a living codebase. When in doubt, read the actual source files and verify against documentation. Happy configuring! 🤖
