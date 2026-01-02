# Deploying the ARM Builder (aarch64) to AWS EC2

This guide covers deploying a native **ARM/aarch64** NixOS remote builder to AWS EC2 using Graviton instances.

## Overview

The ARM builder provides native ARM64 build capabilities, which is faster and more cost-effective than QEMU emulation:

- **Performance**: Native ARM execution (no emulation overhead)
- **Cost**: Graviton instances are ~20% cheaper than equivalent x86 instances
- **Architecture**: t4g.large (2 vCPU, 8GB RAM, AWS Graviton2) - $0.0672/hr
- **Separate from x86 builder**: Runs independently, can have both active simultaneously

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│  macOS (Your Machine)                                   │
│  ┌─────────────────────────────────────────────────┐   │
│  │ /etc/nix/machines                               │   │
│  │ - ec2-builder       x86_64-linux   (x86)        │   │
│  │ - ec2-builder-arm   aarch64-linux  (ARM) ◄─NEW  │   │
│  └─────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────┘
                        │
                        ├─────────────────┬─────────────────────┐
                        ▼                 ▼                     ▼
            ┌───────────────────┐ ┌──────────────────┐  ┌──────────────────┐
            │ EC2 x86 Builder   │ │ EC2 ARM Builder  │  │  Binary Caches   │
            │ (t3.large)        │ │ (t4g.large)      │  │  - cache.nixos   │
            │ x86_64-linux      │ │ aarch64-linux    │  │  - cachix        │
            └───────────────────┘ └──────────────────┘  └──────────────────┘
```

## Prerequisites

### 1. Foundation Infrastructure

The ARM builder depends on foundation and shared resources. Deploy these first (one-time setup):

```bash
# 1. Deploy VPC and networking
nix build .#tf-aws-foundation-network
cd result && terraform init && terraform apply
cd ../..

# 2. Deploy KMS keys for SOPS
nix build .#tf-aws-shared-kms
cd result && terraform init && terraform apply
cd ../..
```

### 2. Required Tools

- AWS CLI configured (`aws configure` or `aws sso login`)
- Terraform >= 1.10.0
- Nix with flakes enabled
- `jq` for JSON processing
- SSH key pair for builder access

### 3. Cross-compilation Setup

You need a way to build ARM AMIs. Options:

**Option A: Use existing x86 builder with remote build** (recommended if x86 builder exists)
```bash
# Your x86 EC2 builder can cross-compile ARM via binary cache
# This is slower but doesn't require local changes
```

**Option B: Use existing ARM EC2 instance**
```bash
# If you have any ARM EC2 instance, you can use it to build the AMI
# Add to /etc/nix/machines temporarily
```

**Option C: Build locally with QEMU emulation** (slowest, ~2-3 hours)
```bash
# Add to nix/modules/darwin-base.nix temporarily:
# boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
# Then: darwin-rebuild switch --flake .#wikigen-mac
```

## Deployment Steps

### Step 1: Build ARM NixOS AMI

```bash
# Build the ARM AMI image (this will be ~100GB)
# Uses cross-compilation or remote builder
nix build .#packages.x86_64-linux.ec2-builder-arm-image

# The result is a VHD file at result/nixos-amazon-image-*.vhd
ls -lh result/
```

**Note**: This step can take 1-3 hours depending on your build method and binary cache hits.

### Step 2: Upload AMI to AWS

Use the existing `aws-import-ami.sh` script:

```bash
# Upload VHD to S3 and import as AMI
./scripts/aws-import-ami.sh \
  --vhd-path result/nixos-amazon-image-*.vhd \
  --ami-name "nixos-builder-arm-$(date +%Y%m%d-%H%M%S)" \
  --description "NixOS ARM Builder - Graviton2" \
  --architecture arm64 \
  --bucket wikigen-artifacts \
  --prefix ami-images

# Save the AMI ID from the output
# Example: ami-0123456789abcdef0
```

### Step 3: Configure SOPS Secrets

Add the ARM builder secrets to your SOPS configuration:

```bash
# Generate SSH key pair for ARM builder
ssh-keygen -t ed25519 -f /tmp/ec2_builder_arm_ed25519 -N "" -C "ec2-builder-arm"

# Add secrets to SOPS (requires Ledger connected)
export GNUPGHOME=~/.gnupg-ledger

# Add private key
./scripts/sops-secret.sh set-file \
  ec2-build-arm/ssh_private_key \
  /tmp/ec2_builder_arm_ed25519

# Add user (admin user on the instance)
./scripts/sops-secret.sh set \
  ec2-build-arm/user \
  "admin"

# Add placeholder for address (will update after deployment)
./scripts/sops-secret.sh set \
  ec2-build-arm/address \
  "PLACEHOLDER"

# Save public key for Terraform
BUILDER_ARM_SSH_KEY=$(cat /tmp/ec2_builder_arm_ed25519.pub)

# Clean up temp files
rm /tmp/ec2_builder_arm_ed25519*
```

### Step 4: Deploy with Terraform

```bash
# Build Terraform configuration from Nix
nix build .#tf-aws-builder-arm-stack

# Initialize Terraform
cd result
terraform init

# Create terraform.tfvars with your values
cat > terraform.tfvars <<EOF
builder_arm_ami_id = "ami-0123456789abcdef0"  # From Step 2
builder_arm_ssh_public_key = "$BUILDER_ARM_SSH_KEY"
builder_arm_instance_type = "t4g.large"  # Or t4g.medium, t4g.xlarge
builder_arm_volume_size = 100  # GB
EOF

# Review the plan
terraform plan

# Deploy!
terraform apply

# Save the public IP from outputs
BUILDER_ARM_IP=$(terraform output -raw builder_arm_public_ip)
echo "ARM Builder IP: $BUILDER_ARM_IP"

cd ../..
```

### Step 5: Update SOPS with Builder IP

```bash
# Update the address in SOPS
./scripts/sops-secret.sh set \
  ec2-build-arm/address \
  "$BUILDER_ARM_IP"
```

### Step 6: Deploy macOS Configuration

```bash
# Rebuild your macOS system to configure the ARM builder
darwin-rebuild switch --flake .#wikigen-mac

# This will:
# 1. Create /etc/nix/ec2_builder_arm_ed25519 (SSH key)
# 2. Create /etc/ssh/ssh_config.d/103-ec2-builder-arm.conf
# 3. Add ec2-builder-arm to /etc/nix/machines
```

### Step 7: Test Connectivity

```bash
# Test SSH connection
ssh ec2-builder-arm "nix --version"

# Expected output: nix (Nix) 2.x.x

# Test remote build capability
ssh ec2-builder-arm "uname -m"

# Expected output: aarch64

# Force a build on the ARM builder
nix build --system aarch64-linux nixpkgs#hello

# Check build log to verify it used ec2-builder-arm
```

## Verification

### Check Nix Machines Configuration

```bash
cat /etc/nix/machines
```

Should show:
```
# EC2 remote builder (x86_64)
ec2-builder x86_64-linux /etc/nix/ec2_builder_ed25519 1 1 big-parallel,benchmark,kvm - -

# EC2 ARM remote builder
ec2-builder-arm aarch64-linux /etc/nix/ec2_builder_arm_ed25519 1 1 big-parallel,benchmark,kvm - -
```

### Check SSH Configuration

```bash
cat /etc/ssh/ssh_config.d/103-ec2-builder-arm.conf
```

Should show your ARM builder configuration.

### Test ARM Build

```bash
# Build a simple ARM package
nix build --system aarch64-linux nixpkgs#cowsay

# Run it (will fail on macOS, but confirms it built for ARM)
file result/bin/cowsay
# Should show: ELF 64-bit LSB executable, ARM aarch64
```

## Usage

### Building ARM Packages

```bash
# Explicitly specify ARM architecture
nix build --system aarch64-linux .#some-package

# Build ARM AMI (will use ARM builder)
nix build .#packages.aarch64-linux.ec2-image-arm
```

### Viewing Build Logs

```bash
# Enable verbose logging
nix build --system aarch64-linux --print-build-logs nixpkgs#hello

# Look for: "copying path ... to 'ssh://ec2-builder-arm'"
```

### SSH to ARM Builder

```bash
# Direct SSH
ssh ec2-builder-arm

# Run commands
ssh ec2-builder-arm "htop"
ssh ec2-builder-arm "df -h /nix/store"
```

## Cost Optimization

### Instance Types

| Type | vCPU | RAM | Price/hr | Use Case |
|------|------|-----|----------|----------|
| t4g.medium | 2 | 4GB | $0.0336 | Light builds, testing |
| t4g.large | 2 | 8GB | $0.0672 | Standard builds (recommended) |
| t4g.xlarge | 4 | 16GB | $0.1344 | Heavy builds, parallel jobs |
| c7g.large | 2 | 4GB | $0.0725 | Compute-optimized (faster CPU) |

### Stopping the Builder

```bash
# Stop when not in use (preserves EIP and data)
aws ec2 stop-instances --instance-ids $(terraform output -raw builder_arm_instance_id)

# Start when needed
aws ec2 start-instances --instance-ids $(terraform output -raw builder_arm_instance_id)

# Note: EIP remains associated, so IP won't change
```

### Destroying the Builder

```bash
cd result  # The terraform directory
terraform destroy
```

## Troubleshooting

### "No machine available" Error

```bash
# Check that ec2-builder-arm is in /etc/nix/machines
cat /etc/nix/machines | grep ec2-builder-arm

# Test SSH connectivity
ssh -vvv ec2-builder-arm

# Check Nix daemon can see the builder
sudo launchctl list | grep nix-daemon
```

### SSH Connection Refused

```bash
# Check security group allows your IP
aws ec2 describe-security-groups \
  --group-ids $(cd result && terraform output -raw builder_arm_security_group_id) \
  --query 'SecurityGroups[0].IpPermissions'

# Check instance is running
aws ec2 describe-instances \
  --instance-ids $(cd result && terraform output -raw builder_arm_instance_id) \
  --query 'Reservations[0].Instances[0].State.Name'
```

### Builds Still Using x86

```bash
# Explicitly request ARM
nix build --system aarch64-linux --print-build-logs .#package

# Check /etc/nix/machines has correct architecture
grep "aarch64-linux" /etc/nix/machines
```

### SOPS Decryption Fails

```bash
# Verify Ledger is connected
export GNUPGHOME=~/.gnupg-ledger
gpg --card-status

# Re-decrypt secrets
sops -d nix/secrets/secrets.yaml | grep ec2-build-arm
```

## Maintenance

### Updating the AMI

```bash
# 1. Build new AMI
nix build .#packages.x86_64-linux.ec2-builder-arm-image

# 2. Upload to AWS (see Step 2)

# 3. Update Terraform
cd result
terraform apply -var="builder_arm_ami_id=ami-NEW_AMI_ID"
```

### Monitoring

```bash
# View CloudWatch logs (requires AWS CLI)
aws logs tail /aws/ec2/nixos-builder-arm --follow

# SSH and check journalctl
ssh ec2-builder-arm "sudo journalctl -f -u nix-daemon"

# Check disk space
ssh ec2-builder-arm "df -h /nix/store"
```

### Binary Cache

The ARM builder runs `nix-serve` on port 5000. To use it as a cache:

```bash
# On your macOS machine, add to nix.conf:
# substituters = http://<BUILDER_ARM_IP>:5000
# trusted-public-keys = <key from builder>

# Get public key from builder
ssh ec2-builder-arm "cat /var/lib/nix-serve/cache-public-key.pem"
```

## Multi-Architecture Workflows

### Building for Both Architectures

```bash
# Build x86 and ARM versions of the same package
nix build --system x86_64-linux .#package -o result-x86
nix build --system aarch64-linux .#package -o result-arm

# Compare
file result-x86/bin/binary
file result-arm/bin/binary
```

### Parallel Builds

Both builders can work simultaneously:

```bash
# This will distribute builds across both builders
nix build .#package1 .#package2 --system x86_64-linux &
nix build .#package3 .#package4 --system aarch64-linux &
wait
```

## Security Notes

- **SSH keys**: Stored in SOPS, encrypted with Ledger GPG key
- **IAM role**: Builder uses KMS for SOPS decryption (no keys on disk)
- **Security group**: SSH only (port 22), consider restricting to your IP
- **IMDSv2**: Enabled by default (metadata service hardening)
- **Encryption**: Root volume encrypted with AWS-managed keys

## Next Steps

1. **Configure secrets management**: See `scripts/README.md` for SOPS workflows
2. **Set up binary cache**: Configure nix-serve for faster subsequent builds
3. **Add CI/CD**: Use GitHub Actions with ARM builder for automated builds
4. **Monitor costs**: Set up AWS budgets and billing alerts

## Related Documentation

- **x86 Builder**: Use `./scripts/deploy-builder.sh` for x86_64 builder
- **SOPS Management**: See `scripts/README.md` for secrets management
- **Infrastructure**: See `docs/guides/infrastructure/aws-infrastructure.md`
- **Terranix**: See `nix/infra/aws/compositions/builder-arm-stack.nix`
