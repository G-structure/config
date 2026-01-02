# Infrastructure Deployment Guide

This guide covers deploying and managing AWS infrastructure using the unified `infra` CLI tool.

## Overview

The `infra` CLI tool provides a unified interface for managing all AWS infrastructure deployment:
- Building NixOS AMI images
- Deploying infrastructure with Terraform (via Terranix)
- Managing infrastructure lifecycle (create, update, destroy)
- Tracking deployment status

## Quick Start

```bash
# 1. List available stacks
./scripts/infra list

# 2. Deploy foundation infrastructure (one-time setup)
./scripts/infra deploy foundation-network
./scripts/infra deploy shared-kms

# 3. Deploy a service (e.g., builder)
./scripts/infra ami builder          # Build, upload, import AMI
./scripts/infra deploy builder       # Deploy infrastructure

# 4. Update infrastructure
./scripts/infra plan builder         # Preview changes
./scripts/infra deploy builder       # Apply changes
```

## Prerequisites

### Required Tools

- **Nix** with flakes enabled
- **AWS CLI** configured (`aws configure sso && aws sso login`)
- **Terraform** >= 1.10.0
- **jq** for JSON processing

### Required Infrastructure

Some stacks depend on others and must be deployed in order:

```
Foundation Layer:
  ├─ foundation-network (VPC, subnets, routing)
  └─ foundation-dns (Route 53 zones) [optional]

Shared Resources Layer:
  ├─ shared-kms (KMS keys for SOPS)
  └─ shared-s3 (S3 buckets, ECR) [optional]

Service Layer:
  ├─ builder (depends on foundation + shared-kms)
  ├─ builder-arm (depends on foundation + shared-kms)
  ├─ matrix (depends on foundation + shared-kms)
  └─ partners (cross-account access) [optional]
```

### AWS Configuration

```bash
# Configure AWS credentials
aws configure sso
aws sso login

# Verify access
aws sts get-caller-identity

# Set environment variables (optional)
export AWS_REGION=us-west-2
export INFRA_S3_BUCKET=wikigen-artifacts
```

## Available Stacks

### Foundation Stacks

#### foundation-network
Core networking infrastructure:
- VPC with public/private subnets
- Internet Gateway and NAT Gateway
- Route tables and routing
- Security group defaults

**Deploy:**
```bash
./scripts/infra deploy foundation-network
```

**Outputs:**
- `vpc_id` - VPC ID
- `public_subnet_ids` - Public subnet IDs
- `private_subnet_ids` - Private subnet IDs

#### foundation-dns
Route 53 DNS configuration:
- Hosted zones for domains
- DNS records
- SSL/TLS certificate validation

**Deploy:**
```bash
./scripts/infra deploy foundation-dns
```

#### foundation (combined)
Deploys both network and DNS together.

```bash
./scripts/infra deploy foundation
```

### Shared Resource Stacks

#### shared-kms
KMS keys for SOPS encryption:
- KMS key for secrets encryption
- Key policies for EC2 instance roles
- Aliases and descriptions

**Deploy:**
```bash
./scripts/infra deploy shared-kms
```

**Outputs:**
- `kms_key_arn` - KMS key ARN for SOPS configuration

**Important:** After deployment, update `.sops.yaml` with the KMS key ARN:
```yaml
creation_rules:
  - kms: "arn:aws:kms:us-west-2:ACCOUNT:key/KEY_ID"
    pgp: "D2A7EC63E350CC488197CB2ED369B07E00FB233E"
```

#### shared-s3
S3 buckets and ECR repositories:
- AMI storage bucket
- Terraform state bucket (with versioning)
- ECR repositories for Docker images
- Bucket policies and lifecycle rules

**Deploy:**
```bash
./scripts/infra deploy shared-s3
```

### Service Stacks

#### builder (x86_64 NixOS Remote Builder)

Deploys a dedicated x86_64 NixOS remote builder on AWS EC2.

**Prerequisites:**
- `foundation-network` deployed
- `shared-kms` deployed
- SSH key pair for builder access

**Complete Deployment:**

```bash
# Step 1: Build, upload, and import AMI (~45-60 minutes)
./scripts/infra ami builder

# Step 2: Get or generate SSH key
# If you already have the key in SOPS:
BUILDER_SSH_KEY=$(sops -d nix/secrets/secrets.yaml | yq -r '.["ec2-build"].ssh_public_key')

# Or generate new key pair (first time only):
ssh-keygen -t ed25519 -f ~/.ssh/nixos-builder -N "" -C "ec2-builder"
BUILDER_SSH_KEY=$(cat ~/.ssh/nixos-builder.pub)

# Step 3: Create terraform.tfvars (AMI ID is auto-saved by infra script)
cat > terraform/terraform-builder/terraform.tfvars <<EOF
builder_ami_id         = "$(cat terraform/terraform-builder/ami-id.txt)"
builder_ssh_public_key = "$BUILDER_SSH_KEY"
EOF

# Optional: Override defaults (instance type, volume size, SSH CIDRs)
# builder_instance_type  = "t3.large"     # default
# builder_volume_size    = 100            # default, in GB
# allowed_ssh_cidrs      = ["0.0.0.0/0"]  # default, allow all

# Step 4: Deploy infrastructure
./scripts/infra deploy builder

# Step 5: Get outputs
cd terraform/terraform-builder && terraform output
```

**Configuration:**
- Instance type: `t3.large` (2 vCPU, 8GB RAM)
- Storage: 110GB gp3 (minimum for NixOS AMI)
- Cost: ~$60/month (24/7) or ~$22/month (part-time)

**Post-Deployment:**

1. Get builder IP and update SOPS secrets:
```bash
# Get the public IP
BUILDER_IP=$(cd terraform/terraform-builder && terraform output -raw builder_public_ip)
echo "Builder IP: $BUILDER_IP"

# Update SOPS secrets
./scripts/sops-secret.sh set ec2-build/address "$BUILDER_IP"
./scripts/sops-secret.sh set ec2-build/user "admin"

# If you generated a new SSH key, add it to SOPS
./scripts/sops-secret.sh set-file ec2-build/ssh_private_key ~/.ssh/nixos-builder
```

2. Rebuild macOS config to deploy builder SSH key and configuration:
```nix
{
  imports = [
    ../nix/modules/darwin/ec2-builder.nix
  ];
}
```

3. Rebuild:
```bash
darwin-rebuild switch --flake .#wikigen-mac
```

4. Test:
```bash
ssh ec2-builder "nix --version"
nix build --system x86_64-linux nixpkgs#hello
```

#### builder-arm (ARM64 NixOS Remote Builder)

Deploys a dedicated ARM64/aarch64 NixOS remote builder on AWS EC2 using Graviton instances.

**Prerequisites:**
- `foundation-network` deployed
- `shared-kms` deployed
- SSH key pair for builder access
- Ability to build ARM images (existing x86 builder or local builder with emulation)

**Complete Deployment:**

```bash
# Step 1: Verify you can build ARM images
# Option A: Check if local builder supports ARM
ssh -p 31022 -i /etc/nix/builder_ed25519 builder@localhost "uname -m"
# Should show: aarch64 or x86_64 (x86 can cross-compile)

# Option B: Use existing x86_64 EC2 builder (if deployed)
ssh ec2-builder "nix --version"

# Step 2: Build, upload, and import ARM AMI (~45-70 minutes)
# This will build for aarch64-linux architecture
./scripts/infra ami builder-arm

# Output will show:
# - Building AMI...
# - VHD file location and size
# - Uploading to S3...
# - Import task ID
# - Progress: XX% (Status: active)
# - Snapshot imported: snap-xxxxx
# - AMI registered: ami-xxxxx

# Step 3: Get or generate SSH key for ARM builder
# If you already have the key in SOPS:
BUILDER_ARM_SSH_KEY=$(sops -d nix/secrets/secrets.yaml | yq -r '.["ec2-build-arm"].ssh_public_key')

# Or generate new key pair (first time only):
ssh-keygen -t ed25519 -f ~/.ssh/nixos-builder-arm -N "" -C "ec2-builder-arm"
BUILDER_ARM_SSH_KEY=$(cat ~/.ssh/nixos-builder-arm.pub)

# Step 4: Create terraform.tfvars (AMI ID is auto-saved by infra script)
cat > terraform/terraform-builder-arm/terraform.tfvars <<EOF
builder_arm_ami_id         = "$(cat terraform/terraform-builder-arm/ami-id.txt)"
builder_arm_ssh_public_key = "$BUILDER_ARM_SSH_KEY"
EOF

# Optional: Override defaults (instance type, volume size, SSH CIDRs)
# builder_arm_instance_type  = "t4g.large"     # default, Graviton2 ARM
# builder_arm_volume_size    = 100             # default, in GB
# allowed_ssh_cidrs          = ["0.0.0.0/0"]   # default, allow all

# Step 5: Review the Terraform plan
./scripts/infra plan builder-arm

# This will show:
# - EC2 instance (t4g.large - ARM Graviton)
# - Elastic IP
# - Security group with SSH access
# - IAM role for KMS access

# Step 6: Deploy infrastructure (~5-10 minutes)
./scripts/infra deploy builder-arm

# When prompted "Apply these changes? (yes/no):", type: yes

# Step 7: Get deployment outputs
cd terraform/terraform-builder-arm
terraform output

# Save these values:
BUILDER_ARM_IP=$(terraform output -raw builder_arm_public_ip)
KMS_KEY_ARN=$(terraform output -raw kms_key_arn)

echo "Builder ARM IP: $BUILDER_ARM_IP"
echo "KMS Key ARN: $KMS_KEY_ARN"

cd ../..
```

**Configuration:**
- Instance type: `t4g.large` (2 vCPU, 8GB RAM, Graviton2 ARM processor)
- Storage: 110GB gp3 (minimum for NixOS AMI)
- Architecture: aarch64-linux (ARM64)
- Cost: ~$48/month (24/7) or ~$18/month (part-time) - **20% cheaper than x86**

**Post-Deployment:**

1. Get builder IP and update SOPS secrets:
```bash
# Get the public IP
BUILDER_ARM_IP=$(cd terraform/terraform-builder-arm && terraform output -raw builder_arm_public_ip)
echo "ARM Builder IP: $BUILDER_ARM_IP"

# Update SOPS secrets (requires Ledger connected)
export GNUPGHOME=~/.gnupg-ledger
./scripts/sops-secret.sh set ec2-build-arm/address "$BUILDER_ARM_IP"
./scripts/sops-secret.sh set ec2-build-arm/user "admin"

# If you generated a new SSH key, add it to SOPS
./scripts/sops-secret.sh set-file ec2-build-arm/ssh_private_key ~/.ssh/nixos-builder-arm

# Verify secrets
sops -d nix/secrets/secrets.yaml | grep -A 5 "ec2-build-arm"
```

2. **Uncomment ARM builder in flake.nix** (if you commented it out for bootstrap):
```nix
# In flake.nix, line ~168 and ~212, uncomment:
./nix/modules/darwin/ec2-builder-arm.nix
```

3. **Rebuild macOS configuration to enable the ARM builder:**
```bash
# This will:
# - Deploy SSH key to /etc/nix/ec2_builder_arm_ed25519
# - Create SSH config at /etc/ssh/ssh_config.d/103-ec2-builder-arm.conf
# - Add ec2-builder-arm to /etc/nix/machines

darwin-rebuild switch --flake .#wikigen-mac
```

4. **Verify the builder configuration:**
```bash
# Check SSH config
cat /etc/ssh/ssh_config.d/103-ec2-builder-arm.conf

# Check Nix machines file
cat /etc/nix/machines | grep ec2-builder-arm
# Should show: ec2-builder-arm aarch64-linux /etc/nix/ec2_builder_arm_ed25519 ...

# Check SSH key was deployed
ls -l /etc/nix/ec2_builder_arm_ed25519
```

5. **Test SSH connectivity:**
```bash
# Test SSH connection
ssh ec2-builder-arm "echo 'Connected successfully'"

# Check architecture
ssh ec2-builder-arm "uname -m"
# Should show: aarch64

# Check Nix version
ssh ec2-builder-arm "nix --version"

# Check available disk space
ssh ec2-builder-arm "df -h /nix/store"
```

6. **Test remote ARM builds:**
```bash
# Build a simple ARM package
nix build --system aarch64-linux nixpkgs#hello --print-build-logs

# Look for: "copying path ... to 'ssh://ec2-builder-arm'"
# This confirms the build happened on the ARM builder

# Verify the binary is ARM
file result/bin/hello
# Should show: ELF 64-bit LSB executable, ARM aarch64

# Try building a more complex package
nix build --system aarch64-linux nixpkgs#cowsay

# Build both x86 and ARM versions in parallel
nix build --system x86_64-linux nixpkgs#hello -o result-x86 &
nix build --system aarch64-linux nixpkgs#hello -o result-arm &
wait

# Compare the binaries
file result-x86/bin/hello
file result-arm/bin/hello
```

**Troubleshooting:**

- **AMI build fails with "unsupported system"**: You need either the x86_64 builder deployed or local builder configured for cross-compilation
- **SSH connection refused**: Check `allowed_ssh_cidrs` in terraform.tfvars matches your current IP
- **Builds not using ARM builder**: Verify `/etc/nix/machines` has `ec2-builder-arm aarch64-linux` entry
- **SOPS decryption fails**: Ensure KMS key policy allows the builder's IAM role (check `kms_key_arn` output)

#### matrix (Matrix Homeserver)

Deploys a Synapse Matrix homeserver on AWS EC2 for self-hosted federated messaging.

**Prerequisites:**
- `foundation-network` deployed
- `shared-kms` deployed
- Domain name configured (for federation and clients)
- SSH key pair for server access

**Complete Deployment:**

```bash
# Step 1: Verify prerequisites are deployed
./scripts/infra list | grep -E "foundation-network|shared-kms"
# Both should show "Initialized" or "Deployed"

# Step 2: Build, upload, and import Matrix AMI (~45-70 minutes)
./scripts/infra ami matrix

# Output will show:
# - Building AMI for matrix...
# - VHD file location and size (~15-20 GB)
# - Uploading to S3...
# - Import task ID
# - Progress: XX% (Status: active)
# - Snapshot imported: snap-xxxxx
# - AMI registered: ami-xxxxx

# Step 3: Generate SSH key for Matrix server
ssh-keygen -t ed25519 -f ~/.ssh/nixos-matrix -N "" -C "matrix-homeserver"

# Step 4: Prepare your domain configuration
# You'll need:
# - Domain name (e.g., example.com)
# - Server name (e.g., matrix.example.com)
# - Admin email for Let's Encrypt

# Step 5: Create terraform.tfvars
cat > terraform/terraform-matrix/terraform.tfvars <<EOF
matrix_ami_id              = "$(cat terraform/terraform-matrix/ami-id.txt)"
matrix_instance_type       = "t3.medium"
matrix_volume_size         = 100
matrix_ssh_public_key      = "$(cat ~/.ssh/nixos-matrix.pub)"
allowed_ssh_cidrs          = ["YOUR.IP.ADDRESS/32"]

# Matrix-specific configuration
matrix_server_name         = "example.com"
matrix_domain              = "matrix.example.com"
matrix_admin_email         = "admin@example.com"
enable_registration        = false
enable_federation          = true
EOF

# Important: Replace with your actual values
# Get your IP: curl ifconfig.me

# Step 6: Review the Terraform plan
./scripts/infra plan matrix

# This will show:
# - EC2 instance (t3.medium)
# - Elastic IP
# - Security group (SSH, HTTP, HTTPS, Matrix federation)
# - IAM role for KMS access
# - PostgreSQL database (RDS) [if configured]

# Step 7: Deploy infrastructure (~5-10 minutes)
./scripts/infra deploy matrix

# When prompted "Apply these changes? (yes/no):", type: yes

# Step 8: Get deployment outputs
cd terraform/terraform-matrix
terraform output

# Save these values:
MATRIX_IP=$(terraform output -raw matrix_public_ip)
MATRIX_DOMAIN=$(terraform output -raw matrix_domain)

echo "Matrix Server IP: $MATRIX_IP"
echo "Matrix Domain: $MATRIX_DOMAIN"

cd ../..
```

**Configuration:**
- Instance type: `t3.medium` (2 vCPU, 4GB RAM) - minimum for Matrix
- Storage: 100GB gp3 (for media storage and database)
- Ports: 22 (SSH), 80 (HTTP), 443 (HTTPS), 8448 (Matrix federation)
- Cost: ~$30/month (24/7) + ~$15/month (RDS if enabled)

**Post-Deployment:**

1. **Configure DNS records:**
```bash
# Add these DNS records to your domain:

# A record for the Matrix server
matrix.example.com    A    $MATRIX_IP

# SRV record for federation (if using custom domain)
_matrix._tcp.example.com    SRV    10 0 8448 matrix.example.com

# Optional: Delegation (if server_name != domain)
# .well-known/matrix/server delegation
```

2. **Update SOPS secrets with Matrix server details:**
```bash
# Ensure Ledger is connected
export GNUPGHOME=~/.gnupg-ledger

# Set the Matrix server IP
./scripts/sops-secret.sh set matrix/address "$MATRIX_IP"

# Set the SSH private key
./scripts/sops-secret.sh set-file matrix/ssh_private_key ~/.ssh/nixos-matrix

# Set the admin user
./scripts/sops-secret.sh set matrix/user "admin"

# Set Matrix-specific secrets
./scripts/sops-secret.sh set matrix/server_name "example.com"
./scripts/sops-secret.sh set matrix/domain "matrix.example.com"

# Generate and set registration shared secret (for creating users)
MATRIX_SECRET=$(openssl rand -base64 32)
./scripts/sops-secret.sh set matrix/registration_shared_secret "$MATRIX_SECRET"

# Verify secrets
sops -d nix/secrets/secrets.yaml | grep -A 8 "matrix"
```

3. **Wait for SSL certificate provisioning:**
```bash
# SSH to the server
ssh -i ~/.ssh/nixos-matrix admin@$MATRIX_IP

# Check Let's Encrypt certificate status
sudo journalctl -u acme-matrix.example.com -f

# Wait for: "Server is ready"
# This can take 2-5 minutes
```

4. **Verify Matrix is running:**
```bash
# Check Synapse service
ssh -i ~/.ssh/nixos-matrix admin@$MATRIX_IP "systemctl status matrix-synapse"

# Check PostgreSQL (if enabled)
ssh -i ~/.ssh/nixos-matrix admin@$MATRIX_IP "systemctl status postgresql"

# Check nginx reverse proxy
ssh -i ~/.ssh/nixos-matrix admin@$MATRIX_IP "systemctl status nginx"
```

5. **Test Matrix server:**
```bash
# Test federation API
curl https://matrix.example.com/_matrix/federation/v1/version
# Should return: {"server":{"name":"Synapse","version":"1.x.x"}}

# Test client API
curl https://matrix.example.com/_matrix/client/versions
# Should return: {"versions":["r0.0.1","r0.1.0",...]}

# Test server well-known (for federation)
curl https://example.com/.well-known/matrix/server
# Should return: {"m.server":"matrix.example.com:8448"}
```

6. **Create admin user:**
```bash
# SSH to the server
ssh -i ~/.ssh/nixos-matrix admin@$MATRIX_IP

# Register admin user using registration shared secret
# (Use the MATRIX_SECRET from step 2)
register_new_matrix_user -c /var/lib/matrix-synapse/homeserver.yaml \
  -u admin \
  -p YOUR_PASSWORD \
  --admin \
  https://localhost:8008

# Or using the shared secret directly:
curl -X POST \
  -d '{"username":"admin","password":"YOUR_PASSWORD","admin":true,"shared_secret":"'$MATRIX_SECRET'"}' \
  https://matrix.example.com/_synapse/admin/v1/register
```

7. **Connect with Matrix client:**
```bash
# Option 1: Element Web (browser)
# Visit: https://app.element.io
# Set homeserver: https://matrix.example.com
# Login with: admin / YOUR_PASSWORD

# Option 2: Element Desktop
# Download from: https://element.io/download
# Set homeserver: https://matrix.example.com

# Option 3: CLI (for testing)
brew install matrix-commander
matrix-commander --homeserver https://matrix.example.com \
  --user-login admin \
  --password YOUR_PASSWORD
```

8. **Configure Matrix settings (optional):**
```bash
# Edit homeserver configuration
ssh -i ~/.ssh/nixos-matrix admin@$MATRIX_IP

# Configuration file location
sudo nano /var/lib/matrix-synapse/homeserver.yaml

# Common settings to adjust:
# - enable_registration: false (disable public signups)
# - max_upload_size: "50M" (media upload limit)
# - enable_metrics: true (Prometheus metrics)
# - presence.enabled: false (reduce server load)

# Restart Synapse after changes
sudo systemctl restart matrix-synapse
```

**Monitoring and Maintenance:**

```bash
# View Synapse logs
ssh -i ~/.ssh/nixos-matrix admin@$MATRIX_IP \
  "sudo journalctl -u matrix-synapse -f"

# Check database size
ssh -i ~/.ssh/nixos-matrix admin@$MATRIX_IP \
  "sudo du -sh /var/lib/postgresql"

# Check media storage
ssh -i ~/.ssh/nixos-matrix admin@$MATRIX_IP \
  "sudo du -sh /var/lib/matrix-synapse/media_store"

# View connected users
curl -H "Authorization: Bearer YOUR_ACCESS_TOKEN" \
  https://matrix.example.com/_synapse/admin/v1/users

# Database maintenance (vacuum)
ssh -i ~/.ssh/nixos-matrix admin@$MATRIX_IP \
  "sudo -u postgres psql synapse -c 'VACUUM FULL;'"
```

**Troubleshooting:**

- **SSL certificate fails**: Check DNS records are correct (`dig matrix.example.com`), ensure port 80 is accessible for ACME challenge
- **Federation not working**: Verify SRV record (`dig _matrix._tcp.example.com SRV`), check port 8448 is open in security group
- **Can't create users**: Verify `registration_shared_secret` is set correctly in homeserver.yaml
- **High memory usage**: Reduce `worker_count` in homeserver.yaml, enable `presence.enabled: false`
- **Database connection errors**: Check PostgreSQL is running (`systemctl status postgresql`)

**Security Notes:**

- Disable public registration unless needed (`enable_registration: false`)
- Use strong passwords for admin accounts
- Regularly update the AMI and redeploy for security patches
- Consider enabling rate limiting in homeserver.yaml
- Set up database backups (PostgreSQL dumps or RDS snapshots)
- Monitor `/var/log/matrix-synapse/homeserver.log` for suspicious activity

**Scaling:**

For larger deployments (1000+ users):
- Upgrade to `t3.large` or `c5.xlarge` instance type
- Enable RDS PostgreSQL instead of local database
- Set up workers for handling federation and client sync
- Use S3 for media storage instead of local disk
- Enable Redis for caching

#### partners (Cross-Account IAM Roles)

Creates IAM roles for cross-account access.

**Deploy:**
```bash
./scripts/infra deploy partners
```

## AMI Management

### Building AMIs

AMI building requires Linux. You have several options:

**Option 1: Use Local Linux Builder (Recommended)**
```bash
# Ensure local builder is running
ssh -p 31022 -i /etc/nix/builder_ed25519 builder@localhost

# Build AMI
./scripts/infra build builder
```

**Option 2: Use Existing EC2 Builder**
```bash
# After deploying x86_64 builder, use it to build ARM images
./scripts/infra build builder-arm
```

**Option 3: GitHub Actions / CI**
```bash
# Build AMIs in CI environment (not yet implemented)
```

### AMI Workflow

The `infra ami` command combines all AMI steps:

```bash
./scripts/infra ami builder
```

This runs:
1. **Build**: Compile NixOS AMI image (`nix build .#ec2-builder-image`)
2. **Upload**: Upload VHD to S3 (`aws s3 cp`)
3. **Import**: Import snapshot and register AMI (`aws ec2 import-snapshot`)

You can also run steps individually:

```bash
# Build only
./scripts/infra build builder

# Upload only (after build)
./scripts/infra upload builder

# Import only (after upload)
./scripts/infra import builder
```

**Duration:**
- Build: 20-40 minutes (depends on cache hits)
- Upload: 5-10 minutes (depends on bandwidth)
- Import: 10-20 minutes (AWS processing time)
- **Total: 45-70 minutes**

### AMI Architecture Support

- **builder**: x86_64 (Intel/AMD)
- **builder-arm**: aarch64 (ARM64, AWS Graviton)
- **matrix**: x86_64

## Terraform Management

### Generating Terraform Configuration

```bash
# Generate Terraform config from Terranix
./scripts/infra terraform builder

# This creates:
#   terraform/terraform-builder/config.tf.json
```

### Terraform Workflow

```bash
# 1. Initialize Terraform backend
./scripts/infra init builder

# 2. Plan changes
./scripts/infra plan builder

# 3. Apply changes
./scripts/infra deploy builder

# 4. Show outputs
cd terraform/terraform-builder
terraform output
```

### Updating Infrastructure

When you update Terranix configuration:

```bash
# 1. Regenerate Terraform config
./scripts/infra terraform builder

# 2. Reinitialize if backend changed
./scripts/infra init builder --reconfigure

# 3. Plan and apply
./scripts/infra plan builder
./scripts/infra deploy builder
```

### Terraform State

Terraform state is stored locally in `terraform/terraform-<stack>/terraform.tfstate`.

**Remote state** can be configured in Terranix modules using S3 backend:

```nix
# nix/infra/aws/services/builder/main.nix
terraform.backend.s3 = {
  bucket = "wikigen-terraform-state";
  key = "builder/terraform.tfstate";
  region = "us-west-2";
};
```

## Common Workflows

### Deploy Everything (Fresh Setup)

```bash
# 1. Foundation
./scripts/infra deploy foundation-network
./scripts/infra deploy shared-kms

# 2. Services (with AMIs)
./scripts/infra ami builder
./scripts/infra deploy builder

./scripts/infra ami builder-arm
./scripts/infra deploy builder-arm

./scripts/infra ami matrix
./scripts/infra deploy matrix
```

### Update a Service

```bash
# 1. Make changes to Terranix config in nix/infra/

# 2. Regenerate and deploy
./scripts/infra terraform builder
./scripts/infra plan builder
./scripts/infra deploy builder
```

### Rebuild AMI (Service Update)

```bash
# 1. Make changes to NixOS config in hosts/

# 2. Build new AMI
./scripts/infra ami builder

# 3. Update terraform.tfvars with new AMI ID
# (AMI ID is in terraform/terraform-builder/ami-id.txt)

# 4. Redeploy (this recreates the instance)
./scripts/infra deploy builder
```

### Destroy Infrastructure

```bash
# Destroy services first
./scripts/infra destroy builder
./scripts/infra destroy builder-arm
./scripts/infra destroy matrix

# Then shared resources
./scripts/infra destroy shared-kms
./scripts/infra destroy shared-s3

# Finally foundation
./scripts/infra destroy foundation-network
```

## Advanced Usage

### Environment Variables

```bash
# Override S3 bucket for AMI storage
export INFRA_S3_BUCKET=my-custom-bucket

# Override AWS region
export AWS_REGION=us-east-1

# Then run commands
./scripts/infra ami builder
```

### Auto-Approve Deployments

```bash
# Skip confirmation prompts (use with caution)
./scripts/infra deploy builder --auto-approve
./scripts/infra destroy builder --auto-approve
```

### Parallel Deployments

Deploy independent stacks in parallel:

```bash
# Terminal 1
./scripts/infra deploy shared-kms

# Terminal 2
./scripts/infra deploy shared-s3

# Terminal 3
./scripts/infra ami builder
```

### Custom Terraform Variables

Edit `terraform/terraform-<stack>/terraform.tfvars` for stack-specific configuration:

```hcl
# terraform/terraform-builder/terraform.tfvars
builder_ami_id         = "ami-0123456789abcdef"
builder_instance_type  = "t3.xlarge"  # Upgrade to larger instance
builder_volume_size    = 200          # Increase storage
builder_ssh_public_key = "ssh-ed25519 AAAA..."
allowed_ssh_cidrs      = ["1.2.3.4/32"]  # Restrict access
```

## Troubleshooting

### AMI Build Fails

**Problem:** Nix build fails with "unsupported system" error.

**Solution:**
- Ensure local Linux builder is running: `ssh -p 31022 builder@localhost`
- Check builder logs: `tail -f ~/Library/Logs/nix-linux-builder/stderr-aarch64.log`
- Restart builder: `darwin-rebuild switch --flake .#wikigen-mac`

### AMI Import Stuck

**Problem:** Import stays at "active" status for hours.

**Solution:**
- This is normal - AWS import can take 15-30 minutes
- Check status: `aws ec2 describe-import-snapshot-tasks --import-task-ids <ID>`
- If truly stuck (>60 min), cancel and retry:
  ```bash
  aws ec2 cancel-import-task --import-task-id <ID>
  ./scripts/infra import builder
  ```

### Terraform Init Fails

**Problem:** Backend configuration changed error.

**Solution:**
```bash
# Reconfigure backend (keeps state)
./scripts/infra init builder --reconfigure

# Or migrate state to new backend
./scripts/infra init builder --migrate-state
```

### Deployment Fails

**Problem:** Terraform apply fails with dependency errors.

**Solution:**
- Ensure dependencies are deployed:
  ```bash
  ./scripts/infra list  # Check deployment status
  ```
- Deploy dependencies first:
  ```bash
  ./scripts/infra deploy foundation-network
  ./scripts/infra deploy shared-kms
  ```

### SSH Connection Fails

**Problem:** Cannot connect to deployed instance.

**Solution:**
- Check security group allows your IP:
  ```bash
  # Update terraform.tfvars
  allowed_ssh_cidrs = ["YOUR.CURRENT.IP/32"]

  ./scripts/infra deploy builder
  ```
- Check instance is running:
  ```bash
  aws ec2 describe-instances --filters "Name=tag:Name,Values=builder"
  ```
- Verify SSH key:
  ```bash
  ssh -i ~/.ssh/nixos-builder admin@BUILDER_IP
  ```

### SOPS Decryption Fails on EC2

**Problem:** Instance cannot decrypt SOPS secrets.

**Solution:**
- Verify KMS key policy allows instance role:
  ```bash
  aws kms describe-key --key-id <KMS_ARN>
  ```
- Check instance has correct IAM role attached
- Re-encrypt secrets with KMS key:
  ```bash
  sops updatekeys nix/secrets/secrets.yaml
  ```

## Cost Optimization

### Instance Sizing

Start small and scale up as needed:

```hcl
# Development (cost-effective)
builder_instance_type = "t3.medium"  # $30/month
builder_volume_size = 110

# Production (performance)
builder_instance_type = "t3.xlarge"  # $120/month
builder_volume_size = 200
```

### Stop Instances When Not in Use

```bash
# Get instance ID
INSTANCE_ID=$(cd terraform/terraform-builder && terraform output -raw builder_instance_id)

# Stop instance (keeps EIP and data)
aws ec2 stop-instances --instance-ids $INSTANCE_ID

# Start when needed
aws ec2 start-instances --instance-ids $INSTANCE_ID

# Savings: ~70% (only pay for EIP + EBS when stopped)
```

### Use Spot Instances

Edit Terranix configuration to use spot instances (80% discount):

```nix
# nix/infra/aws/services/builder/compute.nix
resource.aws_instance.builder = {
  instance_market_options = {
    market_type = "spot";
    spot_options = {
      max_price = "0.10";  # Max hourly price
      spot_instance_type = "persistent";
    };
  };
};
```

## Monitoring and Maintenance

### View Deployment Status

```bash
./scripts/infra list
```

### Check Terraform State

```bash
cd terraform/terraform-builder
terraform show
terraform state list
```

### View Terraform Outputs

```bash
cd terraform/terraform-builder
terraform output

# Or specific output
terraform output -raw builder_public_ip
```

### Update Infrastructure Regularly

```bash
# Update flake dependencies
nix flake update

# Rebuild and redeploy
./scripts/infra ami builder
./scripts/infra deploy builder
```

### Monitor AWS Costs

```bash
# View current month costs
aws ce get-cost-and-usage \
  --time-period Start=2025-01-01,End=2025-01-31 \
  --granularity MONTHLY \
  --metrics UnblendedCost
```

## Migration from Old Scripts

### Migrating from deploy-builder.sh

**Old:**
```bash
./scripts/deploy-builder.sh
```

**New:**
```bash
# Same workflow, more control
./scripts/infra ami builder
./scripts/infra deploy builder
```

### Migrating from update-infra.sh

**Old:**
```bash
./scripts/update-infra.sh builder
```

**New:**
```bash
./scripts/infra terraform builder
./scripts/infra plan builder
./scripts/infra deploy builder
```

### Terraform Directory

The old scripts used `terraform-builder/` directory.
New scripts use `terraform/terraform-builder/` directory.

**Migration:**
```bash
# Move existing state
mv terraform-builder terraform/terraform-builder

# Or start fresh
./scripts/infra destroy builder  # (using old location)
./scripts/infra deploy builder   # (using new location)
```

## Reference

### File Locations

```
terraform/
├── terraform-builder/          Builder infrastructure
├── terraform-builder-arm/      ARM builder infrastructure
├── terraform-matrix/           Matrix homeserver
├── terraform-foundation-network/  VPC and networking
├── terraform-shared-kms/       KMS keys
└── ...

nix/infra/aws/
├── foundation/                 Foundation layer configs
├── shared/                     Shared resources
├── services/                   Service-specific configs
│   ├── builder/
│   ├── builder-arm/
│   └── matrix/
└── compositions/               Stack compositions (what gets deployed)
    ├── builder-stack.nix
    ├── builder-arm-stack.nix
    └── ...
```

### Command Reference

```bash
# AMI Management
infra build <stack>          # Build AMI
infra upload <stack>         # Upload to S3
infra import <stack>         # Import to EC2
infra ami <stack>            # Complete workflow

# Terraform
infra terraform <stack>      # Generate config
infra init <stack>           # Initialize
infra plan <stack>           # Plan changes
infra deploy <stack>         # Deploy
infra update <stack>         # Update (alias)
infra destroy <stack>        # Destroy

# Info
infra list                   # List stacks
infra help                   # Show help
```

### Stack Reference

| Stack | Category | AMI Support | Dependencies |
|-------|----------|-------------|--------------|
| foundation-network | Foundation | No | None |
| foundation-dns | Foundation | No | None |
| foundation | Foundation | No | None |
| shared-kms | Shared | No | None |
| shared-s3 | Shared | No | None |
| shared | Shared | No | None |
| builder | Service | Yes | foundation-network, shared-kms |
| builder-arm | Service | Yes | foundation-network, shared-kms |
| matrix | Service | Yes | foundation-network, shared-kms |
| partners | Service | No | None |

## Related Documentation

- **AWS Infrastructure**: `docs/guides/infrastructure/aws-infrastructure.md`
- **Extending Infrastructure**: `docs/guides/infrastructure/extending-infrastructure.md`
- **SOPS Management**: `scripts/README.md`
- **Builder Setup**: `BUILDER-DEPLOYMENT.md`
- **ARM Builder Setup**: `DEPLOY-ARM-BUILDER.md`

## Support

For issues or questions:
1. Check this guide and related documentation
2. Review Terraform state: `cd terraform/terraform-<stack> && terraform show`
3. Check AWS Console for resource status
4. Review CloudWatch Logs: `/aws/ec2/nixos-<service>`

---

**Last Updated:** 2025-11-15
**Version:** 2.0 (Unified CLI)
