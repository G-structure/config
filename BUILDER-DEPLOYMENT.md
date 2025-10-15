# NixOS Builder Deployment - Quick Reference

This file provides a quick reference for deploying and using the x86_64 NixOS builder on AWS EC2.

## Files Created

### Infrastructure (Terranix)
- `nix/infra/kms.nix` - AWS KMS key for SOPS encryption
- `nix/infra/builder.nix` - EC2 builder infrastructure (IAM, security group, instance)
- `nix/infra/aws-builder.nix` - Combined module importing all infrastructure

### NixOS Configuration
- `nix/profiles/nix-builder.nix` - Builder-optimized profile (minimal, high-performance)
- `hosts/ec2-builder.nix` - Builder host configuration with KMS-based SOPS

### Scripts & Automation
- `scripts/deploy-builder.sh` - Automated deployment script (one command to deploy everything)

### Documentation
- `docs/guides/deployment/builder.md` - Comprehensive deployment guide

### Secrets
- `nix/secrets/builder-secrets.yaml.example` - Template for builder secrets
- `.sops.yaml` - Updated with KMS recipient (commented out until deployed)

### Flake Updates
- Added `ec2-builder-image` package (builds NixOS AMI)
- Added `tf-aws-builder` package (generates Terraform config)

## Quick Start

### 1. Prerequisites

```bash
# Install required tools
brew install awscli terraform jq

# Configure AWS
aws configure

# Verify local Linux builder is working
ssh -p 31022 -i /etc/nix/builder_ed25519 builder@localhost
```

### 2. Deploy (Automated)

```bash
# From project root
./scripts/deploy-builder.sh

# Duration: ~45-60 minutes
# - AMI build: 20-30 min
# - AMI import: 10-20 min
# - Terraform: 5-10 min
```

### 3. Configure macOS

The script will output the builder IP and KMS ARN. Update your secrets:

```bash
# Edit secrets (requires Ledger)
sops nix/secrets/secrets.yaml

# Add:
# ec2-build:
#   user: admin
#   address: BUILDER_IP
#   ssh_private_key: |
#     [your private key]
```

Enable the builder module in `hosts/wikigen-mac.nix`:

```nix
{
  imports = [
    ../nix/modules/darwin/ec2-builder.nix
  ];
}
```

Rebuild:

```bash
darwin-rebuild switch --flake .#wikigen-mac
```

### 4. Test

```bash
# Build a simple x86_64 package
nix build nixpkgs#legacyPackages.x86_64-linux.hello

# Should see "building on ec2-builder" or similar
```

## Manual Deployment Steps

If the automated script fails, follow these manual steps:

```bash
# 1. Build AMI (specify x86_64-linux explicitly)
nix build .#packages.x86_64-linux.ec2-builder-image

# 2. Upload to S3
aws s3 cp result/*.vhd s3://wikigen-artifacts/ami-images/

# 3. Import AMI
aws ec2 import-image --disk-containers file://import-spec.json

# 4. Generate Terraform (builds on host system)
nix build .#tf-aws-builder
mkdir terraform-builder && cd terraform-builder
cp -r ../result/* .

# 5. Configure
cat > terraform.tfvars <<EOF
builder_ami_id = "ami-XXXXXXXX"
builder_instance_type = "t3.large"
builder_volume_size = 100
builder_ssh_public_key = "$(cat ~/.ssh/id_ed25519.pub)"
allowed_ssh_cidrs = ["YOUR.IP/32"]
EOF

# 6. Deploy
terraform init
terraform plan
terraform apply

# 7. Get outputs
terraform output builder_public_ip
terraform output kms_key_arn
```

## Cost Estimate

- **t3.large (running 24/7):** ~$60/month
- **EBS 100GB gp3:** ~$8/month
- **EIP (while stopped):** ~$3.60/month
- **Data transfer:** Variable

**Total (24/7):** ~$71-75/month
**Total (40 hours/week):** ~$22-25/month

### Cost Saving

Stop instance when not in use:

```bash
# Get instance ID
INSTANCE_ID=$(cd terraform-builder && terraform output -raw builder_instance_id)

# Stop
aws ec2 stop-instances --instance-ids $INSTANCE_ID

# Start when needed
aws ec2 start-instances --instance-ids $INSTANCE_ID
```

## Architecture

```
macOS → SSH → EC2 Builder (t3.large, 100GB)
              ├─ NixOS 24.05
              ├─ Nix daemon (8 max jobs)
              ├─ nix-serve (binary cache)
              └─ SOPS (KMS via IAM role)

KMS Key: sops-nix-builder
  └─ Allows builder IAM role to decrypt
  └─ Ledger GPG for local editing
```

## Operations

### Monitor Builder

```bash
# SSH to builder
ssh admin@BUILDER_IP

# Check Nix daemon
systemctl status nix-daemon

# View build logs
journalctl -u nix-daemon -f

# Check disk usage
df -h /nix/store

# Manual garbage collection
sudo nix-collect-garbage -d
```

### Update Builder

```bash
# 1. Build new AMI
nix build .#packages.x86_64-linux.ec2-builder-image

# 2. Upload and import (repeat deploy steps 2-3)

# 3. Update terraform.tfvars with new AMI ID

# 4. Apply
cd terraform-builder
terraform apply  # Will recreate instance
```

### Destroy Infrastructure

```bash
cd terraform-builder
terraform destroy

# Remove AMIs manually from AWS console if desired
```

## Troubleshooting

### Can't SSH to builder

1. Check security group allows your IP
2. Check instance is running
3. Verify SSH key matches terraform.tfvars
4. Check system log: `aws ec2 get-console-output --instance-id $INSTANCE_ID`

### SOPS fails to decrypt on builder

1. Verify KMS key policy allows builder IAM role
2. Check IAM role is attached to instance
3. Test KMS from instance: `aws kms describe-key --key-id $KMS_ARN`
4. Re-encrypt secrets: `sops updatekeys nix/secrets/builder-secrets.yaml`

### Builds don't use remote builder

1. Check SSH connectivity: `ssh -v admin@BUILDER_IP`
2. Verify `/etc/nix/machines` on macOS
3. Test manual build: `nix build --builders "ssh://admin@BUILDER_IP x86_64-linux" nixpkgs#hello`
4. Check builder logs: `ssh admin@BUILDER_IP journalctl -u nix-daemon -f`

## Key Features

✅ **KMS-based secrets** - No manual key distribution to EC2
✅ **Infrastructure as Code** - Terranix + Terraform for reproducibility
✅ **Automated deployment** - One script deploys everything
✅ **Dual encryption** - Ledger GPG (local) + KMS (EC2)
✅ **Production-ready** - Security groups, IAM roles, CloudWatch logging
✅ **Optimized for builds** - Aggressive GC, large disk, fast networking
✅ **Binary caching** - Optional nix-serve for faster rebuilds
✅ **Cost-effective** - Stop when not in use, ~$25/month part-time

## Related Documentation

- **Full Guide:** `docs/guides/deployment/builder.md`
- **SOPS + KMS:** See user-provided guide in the initial message
- **Local Builder:** `docs/guides/builder.md`
- **Matrix Example:** `docs/guides/deployment/terraform-matrix.md` (similar pattern)

## Support

For issues or questions:
1. Check `docs/guides/deployment/builder.md` for detailed troubleshooting
2. Review Terraform state: `cd terraform-builder && terraform show`
3. Check AWS CloudWatch Logs: `/aws/ec2/nixos-builder`
4. Review security group rules and IAM policies

---

**Last Updated:** 2025-10-11
**Status:** Ready for deployment ✅
