# Scripts Directory

Helper scripts for managing the Nix configuration.

## SOPS Secrets Management

### `init-sops.sh` - Initialize SOPS from scratch

Initializes the SOPS secrets management system by:
1. Setting GNUPGHOME for Ledger GPG
2. Copying the example secrets file
3. Encrypting it with SOPS

**Usage:**
```bash
./scripts/init-sops.sh
```

**Requirements:**
- Ledger device connected and unlocked
- SSH/GPG Agent app running on Ledger
- Ledger GPG key already set up

### `sops-secret.sh` - Manage secrets programmatically

Manage individual secrets without manually editing the SOPS file.

**Usage:**
```bash
# Set a secret value
./scripts/sops-secret.sh set aws.access_key AKIAIOSFODNN7EXAMPLE

# Set secret from file
./scripts/sops-secret.sh set-file builder.ssh_private ./builder_ed25519

# Generate SSH key pair (stores both private and public)
./scripts/sops-secret.sh generate-ssh builder.ssh_key ed25519

# Get a secret value (decrypted)
./scripts/sops-secret.sh get aws.access_key

# Delete a secret
./scripts/sops-secret.sh delete old.secret
```

**Requirements:**
- `yq` (YAML processor): Install with `nix-env -iA nixpkgs.yq-go`
- Ledger device connected for encryption/decryption

**Examples:**

Generate SSH keys for Linux builder:
```bash
# Generate ed25519 key pair
./scripts/sops-secret.sh generate-ssh builder.ssh_key ed25519

# Keys will be stored as:
# - builder.ssh_key_private (private key)
# - builder.ssh_key_public (public key)
```

Set AWS credentials:
```bash
./scripts/sops-secret.sh set aws.access_key_id AKIAIOSFODNN7EXAMPLE
./scripts/sops-secret.sh set aws.secret_access_key wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY
```

Import existing SSH key:
```bash
# Generate key locally first
ssh-keygen -t ed25519 -f /tmp/builder_ed25519 -N "" -C "nix-darwin-builder"

# Import to SOPS
./scripts/sops-secret.sh set-file builder.ssh_private /tmp/builder_ed25519
./scripts/sops-secret.sh set-file builder.ssh_public /tmp/builder_ed25519.pub

# Clean up temp files
rm /tmp/builder_ed25519*
```

## Other Scripts

### Cloud deployment scripts
- `build-ec2.sh` - Build EC2 AMI
- `cloud-ops.sh` - Cloud operations helper
- `setup-remote-builder.sh` - Set up remote Nix builder

### Linux builder scripts
- `setup-aarch64-builder.sh` - Set up ARM64 Linux builder
- `fix-remote-builder.sh` - Fix remote builder issues
- `stop-remote-builder.sh` - Stop remote builder VM

## Notes

- All scripts assume you're running from the repository root
- SOPS scripts require Ledger confirmation (~10 seconds timeout)
- Always commit encrypted secrets files to git, never plaintext
