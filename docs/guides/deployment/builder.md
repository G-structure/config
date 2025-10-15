# NixOS Builder Deployment Guide

Deploy a dedicated x86_64 NixOS EC2 instance as a remote Nix builder with AWS KMS-based SOPS secrets management.

## Overview

This guide covers deploying a production-grade remote Nix builder to AWS EC2. The builder provides:

- **x86_64-linux builds** from macOS (or any platform)
- **Zero-key distribution** via AWS KMS + IAM roles for SOPS
- **Binary caching** via nix-serve (optional)
- **Production-ready** infrastructure with Terraform
- **Optimized** for large-scale builds with aggressive GC

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                        macOS Development Machine                 │
│  ┌──────────────┐      ┌─────────────────┐                      │
│  │ Nix Daemon   │─────▶│ EC2 Builder     │                      │
│  │              │      │ (via SSH)       │                      │
│  └──────────────┘      └─────────────────┘                      │
│                                                                   │
│  ┌──────────────┐      ┌─────────────────┐                      │
│  │ SOPS         │─────▶│ Ledger GPG      │                      │
│  │ (secrets)    │      │ (local editing) │                      │
│  └──────────────┘      └─────────────────┘                      │
└─────────────────────────────────────────────────────────────────┘
                                    │
                                    │ SSH over internet
                                    ▼
┌─────────────────────────────────────────────────────────────────┐
│                            AWS Cloud                             │
│  ┌──────────────────────────────────────────────────────────────┤
│  │ EC2 Instance (t3.large, 100GB)                               │
│  │  ┌────────────────────────────────────────────────────────┐  │
│  │  │ NixOS Builder (x86_64-linux)                           │  │
│  │  │  - Nix daemon (builds packages)                        │  │
│  │  │  - nix-serve (binary cache, port 5000)                 │  │
│  │  │  - SOPS (uses KMS via IAM)                             │  │
│  │  └────────────────────────────────────────────────────────┘  │
│  │                                                               │
│  │  IAM Role: nixos-builder-role                                │
│  │    - KMS:Decrypt permission                                  │
│  └──────────────────────────────────────────────────────────────┤
│                                                                   │
│  ┌──────────────────────────────────────────────────────────────┤
│  │ KMS Key: sops-nix-builder                                    │
│  │  - Allows builder IAM role to decrypt                        │
│  │  - Key rotation enabled                                      │
│  │  - CloudTrail audit logging                                  │
│  └──────────────────────────────────────────────────────────────┤
│                                                                   │
│  ┌──────────────────────────────────────────────────────────────┤
│  │ VPC + Security Group                                         │
│  │  - Ingress: SSH (22) from allowed IPs                        │
│  │  - Ingress: nix-serve (5000) from allowed IPs (optional)    │
│  │  - Egress: All (for package downloads)                       │
│  └──────────────────────────────────────────────────────────────┤
└─────────────────────────────────────────────────────────────────┘
```

## Prerequisites

### Required Tools

Install these on your **macOS** machine:

```bash
# Nix (already installed if using this config)
# AWS CLI
brew install awscli

# Terraform
brew install terraform

# jq (for JSON processing)
brew install jq
```

### AWS Account Setup

1. **Configure AWS credentials:**

```bash
aws configure
# AWS Access Key ID: [your key]
# AWS Secret Access Key: [your secret]
# Default region name: us-west-2
# Default output format: json
```

2. **Verify credentials:**

```bash
aws sts get-caller-identity
# Should show your account ID
```

3. **Create S3 bucket for AMI storage** (if it doesn't exist):

```bash
aws s3 mb s3://wikigen-artifacts --region us-west-2
```

### Local Linux Builder

Ensure your local Linux builder VM is working (used to build the x86_64 AMI):

```bash
# Test builder connectivity
ssh -p 31022 -i /etc/nix/builder_ed25519 builder@localhost

# If not running, rebuild your config
darwin-rebuild switch --flake .#wikigen-mac
```

See `docs/guides/builder.md` for troubleshooting the local builder.

## Quick Start (Automated Deployment)

Use the automated deployment script:

```bash
# From project root
./scripts/deploy-builder.sh
```

This script will:
1. Build the NixOS AMI
2. Upload to S3 and import to EC2
3. Deploy infrastructure with Terraform
4. Configure SOPS with KMS
5. Test connectivity

**Duration:** ~45-60 minutes total
- AMI build: 20-30 minutes
- AMI import: 10-20 minutes
- Infrastructure deployment: 5-10 minutes

After successful deployment, skip to [Post-Deployment Configuration](#post-deployment-configuration).

## Manual Deployment (Step-by-Step)

If you prefer manual control or the script fails, follow these steps.

### Step 1: Build the NixOS AMI

Build the AMI using your local Linux builder:

```bash
# From project root
# Must specify x86_64-linux system explicitly
nix build .#packages.x86_64-linux.ec2-builder-image

# Check the result
ls -lh result/
# Should see nixos-amazon-image-*.vhd
```

**Note:** This builds a 100GB disk image optimized for Nix builds.

### Step 2: Upload AMI to S3

```bash
# Find the VHD file
VHD_FILE=$(find result/ -name "*.vhd")

# Upload to S3
aws s3 cp "$VHD_FILE" \
  s3://wikigen-artifacts/ami-images/nixos-builder-$(date +%Y%m%d).vhd
```

### Step 3: Import AMI to EC2

Create an import specification file:

```bash
cat > /tmp/import-spec.json <<EOF
{
  "Description": "NixOS Builder AMI",
  "Format": "VHD",
  "UserBucket": {
    "S3Bucket": "wikigen-artifacts",
    "S3Key": "ami-images/nixos-builder-YYYYMMDD.vhd"
  }
}
EOF
```

Start the import:

```bash
# Import the image
IMPORT_TASK_ID=$(aws ec2 import-image \
  --region us-west-2 \
  --description "NixOS Builder AMI" \
  --disk-containers file:///tmp/import-spec.json \
  --query 'ImportTaskId' \
  --output text)

echo "Import task ID: $IMPORT_TASK_ID"
```

Monitor import progress:

```bash
# Check status
aws ec2 describe-import-image-tasks \
  --region us-west-2 \
  --import-task-ids "$IMPORT_TASK_ID"

# Get AMI ID when complete (Status: completed)
AMI_ID=$(aws ec2 describe-import-image-tasks \
  --region us-west-2 \
  --import-task-ids "$IMPORT_TASK_ID" \
  --query 'ImportImageTasks[0].ImageId' \
  --output text)

echo "AMI ID: $AMI_ID"
```

**Note:** Import takes 10-20 minutes. Status will show progress percentage.

### Step 4: Generate Terraform Configuration

```bash
# Build Terraform configuration from Terranix
nix build .#tf-aws-builder

# Create terraform directory
mkdir -p terraform-builder
cd terraform-builder

# Copy generated config
cp -r ../result/* .
```

### Step 5: Create terraform.tfvars

```bash
cat > terraform.tfvars <<EOF
# NixOS Builder Configuration

builder_ami_id         = "$AMI_ID"
builder_instance_type  = "t3.large"
builder_volume_size    = 100

# Your SSH public key for access
builder_ssh_public_key = "$(cat ~/.ssh/id_ed25519.pub)"

# IMPORTANT: Restrict to your IP for security
# Get your IP: curl ifconfig.me
allowed_ssh_cidrs      = ["YOUR.IP.ADDRESS/32"]
EOF
```

**Security Note:** Replace `YOUR.IP.ADDRESS/32` with your actual public IP.

### Step 6: Deploy with Terraform

```bash
# Initialize Terraform
terraform init

# Plan the deployment
terraform plan

# Apply (will prompt for confirmation)
terraform apply
```

**Resources created:**
- KMS key for SOPS
- IAM role and instance profile
- Security group
- EC2 instance (t3.large)
- Elastic IP (static)
- CloudWatch log group

**Cost estimate:** ~$0.10/hour for t3.large (~$73/month if running 24/7)

### Step 7: Get Deployment Outputs

```bash
# Get builder public IP
BUILDER_IP=$(terraform output -raw builder_public_ip)
echo "Builder IP: $BUILDER_IP"

# Get KMS key ARN
KMS_KEY_ARN=$(terraform output -raw kms_key_arn)
echo "KMS Key ARN: $KMS_KEY_ARN"
```

### Step 8: Update SOPS Configuration

Update `.sops.yaml` to use the KMS key:

```yaml
creation_rules:
  - path_regex: .*\.(yaml|json|env|ini)$
    pgp: >-
      D2A7EC63E350CC488197CB2ED369B07E00FB233E
    kms: "arn:aws:kms:us-west-2:ACCOUNT_ID:key/KEY_ID"  # Add your KMS ARN

  - path_regex: nix/secrets/.*\.yaml$
    pgp: >-
      D2A7EC63E350CC488197CB2ED369B07E00FB233E
    kms: "arn:aws:kms:us-west-2:ACCOUNT_ID:key/KEY_ID"  # Add your KMS ARN
```

Re-encrypt existing secrets:

```bash
# This will add KMS encryption alongside PGP
sops updatekeys nix/secrets/secrets.yaml
```

**Note:** You'll need to confirm on your Ledger device.

### Step 9: Test Connectivity

Wait for the instance to boot (~2-3 minutes after Terraform apply):

```bash
# Test SSH
ssh admin@$BUILDER_IP

# On the instance, test Nix
nix-shell -p hello --run hello
# Should print "Hello, world!"

# Exit
exit
```

## Post-Deployment Configuration

### Update macOS to Use the Builder

#### Option 1: Using Existing Module (Recommended)

The `nix/modules/darwin/ec2-builder.nix` module already supports remote builders via SOPS. Update your secrets:

```bash
# Edit secrets file (requires Ledger)
sops nix/secrets/secrets.yaml
```

Add these entries:

```yaml
ec2-build:
  user: admin
  address: YOUR.BUILDER.IP
  ssh_private_key: |
    -----BEGIN OPENSSH PRIVATE KEY-----
    [your private key that matches the public key in terraform.tfvars]
    -----END OPENSSH PRIVATE KEY-----
```

Then enable the module in `hosts/wikigen-mac.nix`:

```nix
{
  imports = [
    ../nix/modules/darwin/ec2-builder.nix
    # ... other imports
  ];
}
```

Rebuild:

```bash
darwin-rebuild switch --flake .#wikigen-mac
```

#### Option 2: Manual Configuration

Add to `hosts/wikigen-mac.nix`:

```nix
{
  # Nix builders configuration
  nix.buildMachines = [{
    hostName = "YOUR.BUILDER.IP";
    systems = [ "x86_64-linux" "i686-linux" ];
    maxJobs = 8;
    speedFactor = 2;
    supportedFeatures = [ "nixos-test" "benchmark" "big-parallel" "kvm" ];
  }];

  nix.settings.builders-use-substitutes = true;

  # SSH config for builder
  programs.ssh.extraConfig = ''
    Host nixos-builder
      Hostname YOUR.BUILDER.IP
      User admin
      IdentityFile ~/.ssh/id_ed25519
      Compression yes
      ServerAliveInterval 60
  '';
}
```

Rebuild:

```bash
darwin-rebuild switch --flake .#wikigen-mac
```

### Test Remote Building

Test that your macOS can offload builds to the EC2 builder:

```bash
# Build a simple x86_64 package
nix build nixpkgs#legacyPackages.x86_64-linux.hello

# Check that it used the remote builder
# Look for "building on nixos-builder" or similar in output
```

### Enable Binary Cache (Optional)

If you enabled `nix-serve` in the builder profile:

1. **Get the cache public key from the builder:**

```bash
ssh admin@BUILDER_IP "cat /var/lib/nix-serve/cache-public-key.pem"
# Copy this key
```

2. **Add to your macOS config:**

```nix
{
  nix.settings = {
    substituters = [
      "http://BUILDER_IP:5000"  # or https if you set up SSL
    ];
    trusted-public-keys = [
      "nixos-builder:YOUR-PUBLIC-KEY-HERE"
    ];
  };
}
```

3. **Update security group** to allow port 5000 from your IP (if not already done).

## Operations & Maintenance

### Monitoring Builder Status

**Check builder is running:**

```bash
# From macOS
ssh admin@BUILDER_IP "systemctl status nix-daemon"
```

**View build logs:**

```bash
ssh admin@BUILDER_IP "journalctl -u nix-daemon -f"
```

**Check disk space:**

```bash
ssh admin@BUILDER_IP "df -h /nix/store"
```

**Manual garbage collection:**

```bash
ssh admin@BUILDER_IP "sudo nix-collect-garbage -d"
```

### Upgrading the Builder

To deploy a new version of the builder:

1. **Build new AMI:**

```bash
nix build .#packages.x86_64-linux.ec2-builder-image
```

2. **Upload and import** (follow steps 2-3 above)

3. **Update terraform.tfvars** with new AMI ID:

```bash
# Update the AMI ID in terraform.tfvars
builder_ami_id = "ami-new-version"
```

4. **Apply Terraform:**

```bash
cd terraform-builder
terraform apply
```

**Note:** This will **recreate** the instance (EIP will be reassociated automatically).

### Cost Management

**Stop instance when not in use:**

```bash
# Get instance ID
INSTANCE_ID=$(cd terraform-builder && terraform output -raw builder_instance_id)

# Stop instance
aws ec2 stop-instances --instance-ids $INSTANCE_ID

# Start when needed
aws ec2 start-instances --instance-ids $INSTANCE_ID
```

**Cost breakdown (us-west-2):**
- **t3.large:** ~$0.0832/hour (~$60/month if running 24/7)
- **EIP (while running):** Free
- **EIP (while stopped):** ~$0.005/hour (~$3.60/month)
- **EBS (100GB gp3):** ~$8/month
- **Data transfer:** Variable (first 1GB free/month)

**Total monthly cost (running 24/7):** ~$71-75/month
**Total monthly cost (40 hours/week):** ~$22-25/month

### Security Best Practices

1. **Restrict SSH access:**
   - Update `allowed_ssh_cidrs` in terraform.tfvars to your specific IP
   - Use SSH key authentication only (no passwords)

2. **Enable CloudTrail** to audit KMS key usage:

```bash
aws cloudtrail create-trail \
  --name nixos-builder-trail \
  --s3-bucket-name YOUR-TRAIL-BUCKET
```

3. **Review IAM permissions** regularly
4. **Keep NixOS up to date** by rebuilding AMIs periodically
5. **Enable VPC Flow Logs** for network monitoring (optional)

### Backup & Disaster Recovery

**Backup critical data:**

The builder is mostly stateless (all configuration in Git), but you may want to backup:

- `/var/lib/nix-serve/cache-*.pem` (binary cache signing keys)
- Any custom build outputs in `/home/builder`

**Backup strategy:**

```bash
# From macOS, backup signing keys
ssh admin@BUILDER_IP "sudo tar czf /tmp/builder-backup.tar.gz /var/lib/nix-serve"
scp admin@BUILDER_IP:/tmp/builder-backup.tar.gz ./builder-backup-$(date +%Y%m%d).tar.gz
```

**Restore:**

If you need to restore, deploy a new builder and:

```bash
# Upload backup
scp builder-backup-YYYYMMDD.tar.gz admin@NEW_BUILDER_IP:/tmp/

# Restore on new instance
ssh admin@NEW_BUILDER_IP "sudo tar xzf /tmp/builder-backup-YYYYMMDD.tar.gz -C /"
```

## Troubleshooting

### AMI Build Fails

**Problem:** `nix build .#ec2-builder-image` fails

**Solutions:**

1. Ensure you're using the correct flake path:
```bash
nix build .#packages.x86_64-linux.ec2-builder-image
```

2. Check local Linux builder is running:
```bash
ssh -p 31022 -i /etc/nix/builder_ed25519 builder@localhost
```

3. Check builder logs:
```bash
tail -f ~/Library/Logs/nix-linux-builder/stderr-aarch64.log
```

4. Ensure sufficient disk space on builder VM (20GB+ free)

5. Try rebuilding Darwin config:
```bash
darwin-rebuild switch --flake .#wikigen-mac
```

### AMI Import Hangs

**Problem:** Import task stuck at low percentage

**Solutions:**

1. Check import status for errors:
```bash
aws ec2 describe-import-image-tasks --import-task-ids $IMPORT_TASK_ID
```

2. Ensure S3 bucket is in the same region as import
3. Verify IAM permissions for EC2 VM Import/Export
4. VHD file may be corrupted - try rebuilding AMI

### Cannot SSH to Builder

**Problem:** `ssh admin@BUILDER_IP` times out

**Solutions:**

1. **Check security group** allows your IP:
```bash
aws ec2 describe-security-groups --group-ids $(terraform output -raw builder_security_group_id)
```

2. **Check instance is running:**
```bash
aws ec2 describe-instances --instance-ids $(terraform output -raw builder_instance_id)
```

3. **Check system log** for boot errors:
```bash
aws ec2 get-console-output --instance-id $(terraform output -raw builder_instance_id)
```

4. **Verify SSH key** matches terraform.tfvars

### SOPS Decryption Fails on Builder

**Problem:** Services fail with "failed to decrypt secret"

**Solutions:**

1. **Verify KMS key policy** allows builder IAM role:
```bash
aws kms get-key-policy --key-id $(terraform output -raw kms_key_id) --policy-name default
```

2. **Check instance IAM role** is attached:
```bash
aws ec2 describe-instances --instance-ids $(terraform output -raw builder_instance_id) \
  --query 'Reservations[0].Instances[0].IamInstanceProfile'
```

3. **Test KMS access from instance:**
```bash
ssh admin@BUILDER_IP
aws kms describe-key --key-id $KMS_KEY_ARN
```

4. **Re-encrypt secrets** with correct KMS key:
```bash
sops updatekeys nix/secrets/builder-secrets.yaml
```

### Remote Builds Not Working

**Problem:** Builds don't use remote builder

**Solutions:**

1. **Check SSH connectivity:**
```bash
ssh -v admin@BUILDER_IP
```

2. **Verify builder configuration:**
```bash
cat /etc/nix/machines  # on macOS
```

3. **Test manual remote build:**
```bash
nix build --builders "ssh://admin@BUILDER_IP x86_64-linux" nixpkgs#hello
```

4. **Check Nix daemon logs** on builder:
```bash
ssh admin@BUILDER_IP "journalctl -u nix-daemon -f"
```

5. **Ensure builder is trusted:**
```bash
# On macOS
nix show-config | grep trusted-users
```

## Architecture Decisions

### Why KMS Instead of Age Keys?

**Advantages:**
- **Zero key distribution** - no manual key copying to EC2
- **IAM-based access** - leverage AWS identity management
- **Audit logging** - CloudTrail logs all decrypt operations
- **Key rotation** - AWS handles rotation automatically
- **Disaster recovery** - no lost keys if instance is recreated

**Trade-offs:**
- Requires AWS CLI configuration on all machines that edit secrets
- Slightly slower SOPS operations (network call to KMS)
- AWS dependency (can't decrypt without AWS access)

**Mitigation:** Keep PGP recipient (Ledger GPG) for local editing. Use KMS only for EC2 auto-decryption.

### Why Baked AMI Instead of cloud-init?

**Advantages:**
- **Fast boot** - all packages pre-installed
- **Deterministic** - exact same configuration every time
- **Version controlled** - AMI ID tracks configuration changes
- **Rollback** - easily revert to previous AMI

**Trade-offs:**
- Longer initial deployment (need to build AMI)
- Updates require new AMI build and instance replacement

**Best for:** Production environments where consistency > flexibility

### Why t3.large?

**Specifications:**
- 2 vCPUs (Intel Xeon, 3.1 GHz)
- 8 GB RAM
- Up to 5 Gbps network
- Burstable CPU credits

**Good for:**
- Small to medium builds
- Occasional usage (accumulates credits when idle)
- Cost-conscious deployments

**Consider upgrading to:**
- **t3.xlarge** (4 vCPU, 16GB) for large builds
- **c6i.2xlarge** (8 vCPU, 16GB) for sustained high-performance
- **c7a.4xlarge** (16 vCPU, 32GB) for massive parallel builds

Cost comparison:
- t3.large: ~$60/month
- t3.xlarge: ~$120/month
- c6i.2xlarge: ~$250/month
- c7a.4xlarge: ~$520/month

## Related Documentation

- [SOPS + KMS Integration](../secrets-management/sops.md#aws-kms-setup)
- [Local Linux Builder](../builder.md)
- [EC2 Base Configuration](../../reference/modules/ec2-base.md)
- [Terranix Infrastructure](../../reference/terranix.md)
- [Matrix Deployment Example](./terraform-matrix.md) (similar architecture)

## Summary

You now have a dedicated x86_64 NixOS builder running on AWS EC2 with:

✅ **KMS-based secrets** (no manual key distribution)
✅ **Infrastructure as Code** (Terranix + Terraform)
✅ **Automated deployment** (one script to rule them all)
✅ **Production-ready** (monitoring, logging, security)
✅ **Cost-effective** (~$25/month for part-time use)

**Next steps:**

1. Build some packages to test it:
   ```bash
   nix build nixpkgs#legacyPackages.x86_64-linux.firefox
   ```

2. Set up binary caching for faster rebuilds

3. Monitor costs and adjust instance size as needed

4. Consider adding auto-stop/start with Lambda for additional savings

Happy building! 🚀
