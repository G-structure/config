#!/usr/bin/env bash
# Deploy Matrix Homeserver to AWS EC2
# This script automates the entire deployment process:
# 1. Build NixOS AMI
# 2. Upload to S3 and import
# 3. Deploy infrastructure with Terraform
#
# Usage:
#   MATRIX_DOMAIN=example.com ./scripts/deploy-matrix.sh
#
# Environment Variables:
#   MATRIX_DOMAIN             - Your domain name (required)
#   MATRIX_ZONE_ID            - Route 53 hosted zone ID (optional)
#   MATRIX_SSH_PUBLIC_KEY     - SSH public key for access (optional)
#   S3_VHD_KEY                - Skip build/upload, use existing VHD from S3
#   MATRIX_S3_BUCKET          - S3 bucket for AMI images (default: wikigen-artifacts)
#   TERRAFORM_STATE_BUCKET    - S3 bucket for Terraform state (default: wikigen-terraform-state)
#   AWS_REGION                - AWS region (default: us-west-2)
#   REBUILD_AMI               - Set to 1 to force AMI rebuild (default: 0)

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
S3_BUCKET="${MATRIX_S3_BUCKET:-wikigen-artifacts}"
S3_PREFIX="${MATRIX_S3_PREFIX:-ami-images}"
AWS_REGION="${AWS_REGION:-us-west-2}"
TERRAFORM_DIR="$PROJECT_ROOT/terraform/terraform-matrix"
TERRAFORM_STATE_BUCKET="${TERRAFORM_STATE_BUCKET:-wikigen-terraform-state}"

# Allow skipping build/upload if S3_VHD_KEY is set
S3_VHD_KEY="${S3_VHD_KEY:-}"

# Control AMI rebuild
REBUILD_AMI="${REBUILD_AMI:-0}"

# Required variables
MATRIX_DOMAIN="${MATRIX_DOMAIN:-}"
MATRIX_ZONE_ID="${MATRIX_ZONE_ID:-}"
MATRIX_SSH_PUBLIC_KEY="${MATRIX_SSH_PUBLIC_KEY:-}"

# Minimum volume size (AMI requires at least 51GB)
MIN_VOLUME_SIZE=60

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() {
    echo -e "${BLUE}ℹ${NC} $1"
}

log_success() {
    echo -e "${GREEN}✓${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}⚠${NC} $1"
}

log_error() {
    echo -e "${RED}✗${NC} $1"
}

log_section() {
    echo ""
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""
}

check_prerequisites() {
    log_section "1. Checking Prerequisites"

    # Check for required tools
    local missing_tools=()

    if ! command -v nix &> /dev/null; then
        missing_tools+=("nix")
    fi

    if ! command -v aws &> /dev/null; then
        missing_tools+=("aws")
    fi

    if ! command -v terraform &> /dev/null; then
        missing_tools+=("terraform")
    fi

    if ! command -v jq &> /dev/null; then
        missing_tools+=("jq")
    fi

    if [ ${#missing_tools[@]} -ne 0 ]; then
        log_error "Missing required tools: ${missing_tools[*]}"
        exit 1
    fi

    log_success "All required tools are installed"

    if [ -z "$MATRIX_DOMAIN" ]; then
        log_error "MATRIX_DOMAIN environment variable is required"
        log_info "Example: export MATRIX_DOMAIN=example.com"
        exit 1
    fi

    log_success "Matrix Domain: $MATRIX_DOMAIN"

    # Check AWS credentials
    if ! aws sts get-caller-identity &> /dev/null; then
        log_error "AWS credentials not configured"
        log_info "Run: aws configure"
        exit 1
    fi

    local aws_account_id=$(aws sts get-caller-identity --query Account --output text)
    log_success "AWS credentials configured (Account: $aws_account_id)"

    # Check S3 bucket exists
    if ! aws s3 ls "s3://$S3_BUCKET" &> /dev/null; then
        log_warning "S3 bucket $S3_BUCKET does not exist. Creating..."
        aws s3 mb "s3://$S3_BUCKET" --region "$AWS_REGION"
        log_success "Created S3 bucket: $S3_BUCKET"
    else
        log_success "S3 bucket exists: $S3_BUCKET"
    fi

    # Check Terraform state bucket exists
    if ! aws s3 ls "s3://$TERRAFORM_STATE_BUCKET" &> /dev/null; then
        log_warning "Terraform state bucket $TERRAFORM_STATE_BUCKET does not exist. Creating..."
        aws s3 mb "s3://$TERRAFORM_STATE_BUCKET" --region "$AWS_REGION"
        aws s3api put-bucket-versioning --bucket "$TERRAFORM_STATE_BUCKET" --versioning-configuration Status=Enabled
        log_success "Created Terraform state bucket: $TERRAFORM_STATE_BUCKET"
    else
        log_success "Terraform state bucket exists: $TERRAFORM_STATE_BUCKET"
    fi
}

# Build AMI
build_ami() {
    log_section "2. Building NixOS Matrix AMI"

    log_info "Building AMI using local Linux builder..."
    log_info "This may take 20-30 minutes depending on your machine..."

    cd "$PROJECT_ROOT"

    # Build the AMI - must specify x86_64-linux system
    log_info "Building for x86_64-linux using local Linux builder..."
    if nix build .#packages.x86_64-linux.ec2-matrix-image --print-out-paths > /tmp/matrix-ami-path.txt 2>&1; then
        local ami_path=$(tail -n1 /tmp/matrix-ami-path.txt)
        log_success "AMI built successfully: $ami_path"
        echo "$ami_path" > "$TERRAFORM_DIR/ami-path.txt"
    else
        log_error "AMI build failed"
        cat /tmp/matrix-ami-path.txt
        exit 1
    fi
}

# Setup VM Import role
setup_vmimport_role() {
    log_info "Checking VM Import service role..."

    # Check if vmimport role exists
    local role_exists=false
    if aws iam get-role --role-name vmimport &> /dev/null; then
        role_exists=true
        # Check if policy is attached
        if aws iam get-role-policy --role-name vmimport --policy-name vmimport &> /dev/null; then
            log_success "VM Import role already exists with policy"
            return 0
        else
            log_warning "VM Import role exists but policy missing, adding policy..."
        fi
    else
        log_info "Creating VM Import service role..."
    fi

    # Create the role if it doesn't exist
    if [ "$role_exists" = false ]; then
        # Create trust policy
        local trust_policy=$(cat <<'EOF'
{
   "Version": "2012-10-17",
   "Statement": [
      {
         "Effect": "Allow",
         "Principal": { "Service": "vmie.amazonaws.com" },
         "Action": "sts:AssumeRole",
         "Condition": {
            "StringEquals":{
               "sts:Externalid": "vmimport"
            }
         }
      }
   ]
}
EOF
)

        # Create the role
        echo "$trust_policy" > /tmp/vmimport-trust-policy.json
        aws iam create-role --role-name vmimport --assume-role-policy-document file:///tmp/vmimport-trust-policy.json
    fi

    # Create role policy
    local role_policy=$(cat <<EOF
{
   "Version": "2012-10-17",
   "Statement": [
      {
         "Effect": "Allow",
         "Action": [
            "s3:GetBucketLocation",
            "s3:GetObject",
            "s3:ListBucket"
         ],
         "Resource": [
            "arn:aws:s3:::${S3_BUCKET}",
            "arn:aws:s3:::${S3_BUCKET}/*"
         ]
      },
      {
         "Effect": "Allow",
         "Action": [
            "ec2:ModifySnapshotAttribute",
            "ec2:CopySnapshot",
            "ec2:RegisterImage",
            "ec2:Describe*"
         ],
         "Resource": "*"
      }
   ]
}
EOF
)

    # Attach role policy
    echo "$role_policy" > /tmp/vmimport-role-policy.json
    aws iam put-role-policy --role-name vmimport --policy-name vmimport --policy-document file:///tmp/vmimport-role-policy.json

    log_success "VM Import role created"
    log_info "Waiting for IAM role to propagate (30 seconds)..."
    sleep 30
}

# Upload AMI to S3
upload_ami() {
    log_section "3. Uploading AMI to S3"

    local ami_path=$(cat "$TERRAFORM_DIR/ami-path.txt")
    local vhd_file=$(find "$ami_path" -name "*.vhd" | head -n1)

    if [ -z "$vhd_file" ]; then
        log_error "No VHD file found in $ami_path"
        exit 1
    fi

    local vhd_size=$(du -h "$vhd_file" | cut -f1)
    log_info "VHD file: $vhd_file (size: $vhd_size)"

    local timestamp=$(date +%Y%m%d-%H%M%S)
    local s3_key="$S3_PREFIX/nixos-matrix-$timestamp.vhd"
    local s3_url="s3://$S3_BUCKET/$s3_key"

    log_info "Uploading to $s3_url..."
    if aws s3 cp "$vhd_file" "$s3_url"; then
        log_success "Upload complete"
        echo "$s3_key" > "$TERRAFORM_DIR/s3-key.txt"
    else
        log_error "Upload failed"
        exit 1
    fi
}

# Import AMI (using snapshot method - more reliable for NixOS)
import_ami() {
    log_section "4. Importing Snapshot and Registering AMI"

    local s3_key=$(cat "$TERRAFORM_DIR/s3-key.txt")

    # Create import specification for snapshot
    local disk_container=$(cat <<EOF
{
  "Description": "NixOS Matrix Snapshot",
  "Format": "VHD",
  "UserBucket": {
    "S3Bucket": "$S3_BUCKET",
    "S3Key": "$s3_key"
  }
}
EOF
)

    log_info "Starting snapshot import (recommended method for NixOS)..."
    local import_task_id=$(echo "$disk_container" | aws ec2 import-snapshot \
        --region "$AWS_REGION" \
        --description "NixOS Matrix Snapshot" \
        --disk-container "file:///dev/stdin" \
        --query 'ImportTaskId' \
        --output text)

    if [ -z "$import_task_id" ]; then
        log_error "Failed to start snapshot import"
        exit 1
    fi

    log_info "Import task ID: $import_task_id"
    echo "$import_task_id" > "$TERRAFORM_DIR/import-task-id.txt"

    # Wait for snapshot import to complete
    log_info "Waiting for snapshot import (this may take 10-20 minutes)..."
    local status=""
    local progress=0

    while [ "$status" != "completed" ]; do
        sleep 30
        local import_status=$(aws ec2 describe-import-snapshot-tasks \
            --region "$AWS_REGION" \
            --import-task-ids "$import_task_id" \
            --query 'ImportSnapshotTasks[0]' \
            --output json)

        status=$(echo "$import_status" | jq -r '.SnapshotTaskDetail.Status')
        progress=$(echo "$import_status" | jq -r '.SnapshotTaskDetail.Progress // "0"')

        if [ "$status" == "deleted" ] || [ "$status" == "deleting" ]; then
            log_error "Snapshot import failed or was cancelled"
            echo "$import_status" | jq .
            exit 1
        fi

        log_info "Progress: ${progress}% (Status: $status)"
    done

    # Get snapshot ID
    local snapshot_id=$(aws ec2 describe-import-snapshot-tasks \
        --region "$AWS_REGION" \
        --import-task-ids "$import_task_id" \
        --query 'ImportSnapshotTasks[0].SnapshotTaskDetail.SnapshotId' \
        --output text)

    log_success "Snapshot imported: $snapshot_id"
    echo "$snapshot_id" > "$TERRAFORM_DIR/snapshot-id.txt"

    # Register AMI from snapshot
    log_info "Registering AMI from snapshot..."
    local ami_id=$(aws ec2 register-image \
        --region "$AWS_REGION" \
        --name "nixos-matrix-$(date +%Y%m%d-%H%M%S)" \
        --description "NixOS Matrix AMI" \
        --architecture x86_64 \
        --root-device-name /dev/xvda \
        --virtualization-type hvm \
        --ena-support \
        --block-device-mappings "[{\"DeviceName\":\"/dev/xvda\",\"Ebs\":{\"SnapshotId\":\"$snapshot_id\",\"VolumeType\":\"gp3\",\"DeleteOnTermination\":true}}]" \
        --query 'ImageId' \
        --output text)

    if [ -z "$ami_id" ]; then
        log_error "Failed to register AMI"
        exit 1
    fi

    log_success "AMI registered: $ami_id"
    echo "$ami_id" > "$TERRAFORM_DIR/ami-id.txt"
}

generate_terraform() {
    log_section "5. Generating Terraform Configuration"

    cd "$PROJECT_ROOT"

    log_info "Building Terraform configuration from Terranix..."
    if nix build .#tf-aws-matrix-stack --out-link "$TERRAFORM_DIR/config"; then
        log_success "Terraform configuration generated"
    else
        log_error "Failed to generate Terraform configuration"
        exit 1
    fi

    # Create terraform.tfvars
    local ami_id=$(cat "$TERRAFORM_DIR/ami-id.txt")
    local ssh_public_key=""

    # Get SSH public key from environment, file, or prompt
    if [ -n "$MATRIX_SSH_PUBLIC_KEY" ]; then
        ssh_public_key="$MATRIX_SSH_PUBLIC_KEY"
        log_success "Using SSH key from MATRIX_SSH_PUBLIC_KEY environment variable"
    elif [ -f "$HOME/.ssh/id_ed25519.pub" ]; then
        ssh_public_key=$(cat "$HOME/.ssh/id_ed25519.pub")
        log_success "Using SSH key from ~/.ssh/id_ed25519.pub"
    elif [ -f "$HOME/.ssh/id_rsa.pub" ]; then
        ssh_public_key=$(cat "$HOME/.ssh/id_rsa.pub")
        log_success "Using SSH key from ~/.ssh/id_rsa.pub"
    else
        log_warning "No SSH public key found. Please add your SSH key manually."
        ssh_public_key="# Add your SSH public key here"
    fi

    cat > "$TERRAFORM_DIR/terraform.tfvars" <<EOF
# Matrix Server Terraform Variables
# Generated on $(date)

matrix_ami_id          = "$ami_id"
matrix_domain          = "$MATRIX_DOMAIN"
matrix_instance_type   = "t3.medium"
matrix_volume_size     = $MIN_VOLUME_SIZE
matrix_ssh_public_key  = "$ssh_public_key"
EOF

    # Add zone ID if provided
    if [ -n "$MATRIX_ZONE_ID" ]; then
        echo "matrix_zone_id         = \"$MATRIX_ZONE_ID\"" >> "$TERRAFORM_DIR/terraform.tfvars"
    fi

    log_success "Created terraform.tfvars"
    log_warning "IMPORTANT: Edit terraform.tfvars to configure DNS and security settings"
}

apply_terraform() {
    log_section "6. Deploying Infrastructure with Terraform"

    cd "$TERRAFORM_DIR"

    # Copy Terraform configuration
    if [ -L config ] && [ -f config ]; then
        cp -L config config.tf.json
    elif [ -d config ]; then
        cp -r config/* .
    else
        log_error "Unexpected config format"
        exit 1
    fi

    log_info "Initializing Terraform..."

    # Try regular init first
    if terraform init 2>&1 | tee /tmp/terraform-init.log; then
        log_success "Terraform initialized"
    else
        # Check if failure is due to backend configuration change
        if grep -q "Backend configuration changed" /tmp/terraform-init.log; then
            log_warning "Backend configuration has changed"
            echo ""
            echo "Options:"
            echo "  1. Reconfigure (keep existing state, use new backend config)"
            echo "  2. Migrate state (migrate existing state to new backend)"
            echo "  3. Abort"
            echo ""
            read -p "Select option (1/2/3): " backend_option

            case "$backend_option" in
                1)
                    log_info "Reconfiguring Terraform backend..."
                    if terraform init -reconfigure; then
                        log_success "Terraform reconfigured"
                    else
                        log_error "Terraform reconfiguration failed"
                        exit 1
                    fi
                    ;;
                2)
                    log_info "Migrating Terraform state..."
                    if terraform init -migrate-state; then
                        log_success "Terraform state migrated"
                    else
                        log_error "Terraform state migration failed"
                        exit 1
                    fi
                    ;;
                *)
                    log_info "Deployment cancelled"
                    exit 0
                    ;;
            esac
        else
            log_error "Terraform initialization failed"
            cat /tmp/terraform-init.log
            exit 1
        fi
    fi

    log_info "Planning Terraform changes..."
    if terraform plan -out=tfplan; then
        log_success "Terraform plan created"
    else
        log_error "Terraform plan failed"
        exit 1
    fi

    log_info "Applying Terraform configuration..."
    log_warning "This will create AWS resources and may incur costs."
    read -p "Continue? (yes/no): " confirm

    if [ "$confirm" != "yes" ]; then
        log_info "Deployment cancelled"
        exit 0
    fi

    if terraform apply tfplan; then
        log_success "Infrastructure deployed"
    else
        log_error "Terraform apply failed"
        exit 1
    fi

    # Get outputs
    local matrix_ip=$(terraform output -raw matrix_public_ip)
    log_success "Matrix Server IP: $matrix_ip"
}

print_summary() {
    log_section "Deployment Complete!"

    local matrix_ip=$(cd "$TERRAFORM_DIR" && terraform output -raw matrix_public_ip 2>/dev/null || echo "N/A")

    cat <<EOF

${GREEN}✓ Matrix Homeserver Deployed Successfully!${NC}

${BLUE}Server Information:${NC}
  Public IP:       $matrix_ip
  Domain:          matrix.$MATRIX_DOMAIN
  TURN Domain:     turn.$MATRIX_DOMAIN
  Federation:      https://$MATRIX_DOMAIN (via .well-known)

${BLUE}Next Steps:${NC}
  1. Update DNS records (if not using Terraform DNS module):
     matrix.$MATRIX_DOMAIN → $matrix_ip
     turn.$MATRIX_DOMAIN   → $matrix_ip
     $MATRIX_DOMAIN        → $matrix_ip (for .well-known)

  2. SSH to server and verify services:
     ssh admin@$matrix_ip
     systemctl status matrix-synapse nginx coturn postgresql

  3. Create admin user:
     sudo -u matrix-synapse register_new_matrix_user \\
       -c /etc/matrix-synapse/homeserver.yaml -u admin -a

  4. Test federation:
     https://federationtester.matrix.org/

  5. Configure Element Web or other clients

${YELLOW}Important:${NC}
  - Services may take 2-3 minutes to fully start after boot
  - Ensure SOPS secrets are properly deployed (matrix needs them)
  - TURN ports (3478, 5349, 49152-65535 UDP) must be open for voice/video

EOF
}

main() {
    log_info "Matrix Homeserver Deployment Script"
    log_info "This will deploy a Matrix homeserver to AWS EC2"
    echo ""

    # Create terraform directory
    mkdir -p "$TERRAFORM_DIR"

    # Run deployment steps
    check_prerequisites

    # Conditional AMI rebuild logic
    if [ "$REBUILD_AMI" = "1" ]; then
        log_info "REBUILD_AMI=1: Forcing AMI rebuild"
        build_ami
        upload_ami
        setup_vmimport_role
        import_ami
    elif [ -n "$S3_VHD_KEY" ]; then
        log_info "Using existing VHD at s3://$S3_BUCKET/$S3_VHD_KEY"
        echo "$S3_VHD_KEY" > "$TERRAFORM_DIR/s3-key.txt"
        setup_vmimport_role
        import_ami
    elif [ -f "$TERRAFORM_DIR/ami-id.txt" ]; then
        local existing_ami=$(cat "$TERRAFORM_DIR/ami-id.txt")
        log_info "Found existing AMI ID: $existing_ami"
        log_info "Skipping AMI rebuild (set REBUILD_AMI=1 to force rebuild)"
        log_info "Proceeding with Terraform deployment..."
    else
        log_warning "No existing AMI found, building new AMI..."
        build_ami
        upload_ami
        setup_vmimport_role
        import_ami
    fi

    generate_terraform
    apply_terraform
    print_summary
}

main
