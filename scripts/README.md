# Scripts Directory

Helper scripts for managing the Nix configuration.

## AWS EC2 Builder Deployment

### `deploy-builder.sh` - Deploy NixOS Builder to AWS EC2

Comprehensive end-to-end deployment script that automates:
1. Build NixOS AMI image (using local Linux builder)
2. Upload VHD to S3 and import as snapshot
3. Register AMI from snapshot
4. Generate and apply Terraform configuration
5. Update SOPS with KMS key
6. Test connectivity to deployed builder

**Usage:**
```bash
# Full deployment with SSH key
BUILDER_SSH_KEY="ssh-ed25519 AAAA... user@host" ./scripts/deploy-builder.sh

# Skip build, use existing VHD
S3_VHD_KEY="ami-images/nixos-builder-20251012-021754.vhd" \
BUILDER_SSH_KEY="ssh-ed25519 AAAA... user@host" \
./scripts/deploy-builder.sh
```

**Environment Variables:**
- `BUILDER_SSH_KEY` - SSH public key for builder access (required)
- `S3_VHD_KEY` - Skip build/upload, use existing VHD from S3 (optional)
- `BUILDER_S3_BUCKET` - S3 bucket for AMI images (default: wikigen-artifacts)
- `TERRAFORM_STATE_BUCKET` - S3 bucket for Terraform state (default: wikigen-terraform-state)
- `AWS_REGION` - AWS region (default: us-west-2)

**Requirements:**
- AWS credentials configured (`aws configure`)
- Local Linux builder running (managed by `nix/modules/darwin/linux-builder.nix`)
- Terraform installed
- `jq` installed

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
- `yq` (YAML processor) - automatically available via `nix/modules/secrets/sops.nix`
- Ledger device connected for encryption/decryption

**Examples:**

Generate SSH keys for builder:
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
ssh-keygen -t ed25519 -f /tmp/builder_ed25519 -N "" -C "nix-builder"

# Import to SOPS
./scripts/sops-secret.sh set-file builder.ssh_private /tmp/builder_ed25519
./scripts/sops-secret.sh set-file builder.ssh_public /tmp/builder_ed25519.pub

# Clean up temp files
rm /tmp/builder_ed25519*
```

## Building EC2 Images

For building EC2 AMI images, use the declarative Nix commands instead of legacy scripts:

```bash
# Build EC2 AMI image (uses local Linux builder automatically)
nix build .#packages.x86_64-linux.ec2-builder-image

# Build Terraform configuration
nix build .#tf-aws-builder

# List all available cloud builds
nix flake show
```

The local Linux builder is fully managed by `nix/modules/darwin/linux-builder.nix` and runs automatically via launchd on macOS.

## Notes

- All scripts assume you're running from the repository root
- SOPS scripts require Ledger confirmation (~10 seconds timeout)
- Always commit encrypted secrets files to git, never plaintext
- Legacy build scripts removed - use declarative `nix build` commands instead
