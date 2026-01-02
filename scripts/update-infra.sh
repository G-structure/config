#!/usr/bin/env bash
# Update Infrastructure
# Quick updates for Terraform changes (security groups, IAM, tags, etc.)
# Optionally rebuild and upload AMIs
#
# Usage:
#   ./scripts/update-infra.sh builder              # Update builder (no AMI rebuild)
#   ./scripts/update-infra.sh matrix               # Update matrix (no AMI rebuild)
#   ./scripts/update-infra.sh partners             # Update partners
#   BUILD_AMI=1 ./scripts/update-infra.sh builder  # Rebuild and upload builder AMI
#   BUILD_AMI=1 ./scripts/update-infra.sh matrix   # Rebuild and upload matrix AMI
#
# Environment Variables:
#   BUILD_AMI           - Set to 1 to rebuild and upload AMI (default: 0)
#   S3_BUCKET           - S3 bucket for AMI storage (default: wikigen-artifacts)
#   AWS_REGION          - AWS region (default: us-west-2)
#
# This script:
# 1. Optionally builds and uploads AMI
# 2. Builds the Terraform configuration from Terranix
# 3. Runs terraform plan to review changes
# 4. Optionally runs terraform apply

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Parse arguments
STACK="${1:-builder}"
TERRAFORM_ROOT="$PROJECT_ROOT/terraform"
TERRAFORM_DIR="$TERRAFORM_ROOT/terraform-$STACK"

# Configuration
BUILD_AMI="${BUILD_AMI:-0}"
S3_BUCKET="${S3_BUCKET:-wikigen-artifacts}"
S3_PREFIX="ami-images"
AWS_REGION="${AWS_REGION:-us-west-2}"

# Colors
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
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
    echo -e "\033[0;31m✗${NC} $1"
}

log_section() {
    echo ""
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""
}

build_ami() {
    log_section "Building AMI for $STACK"

    local image_target
    case "$STACK" in
        builder)
            image_target="ec2-builder-image"
            ;;
        matrix)
            image_target="ec2-matrix-image"
            ;;
        *)
            log_error "AMI building not supported for $STACK"
            return 1
            ;;
    esac

    log_info "Building $image_target using Linux builder..."
    log_info "This may take 20-30 minutes..."

    cd "$PROJECT_ROOT"

    if nix build ".#packages.x86_64-linux.$image_target" --print-out-paths > /tmp/${STACK}-ami-path.txt 2>&1; then
        local ami_path=$(tail -n1 /tmp/${STACK}-ami-path.txt)
        log_success "AMI built: $ami_path"
        echo "$ami_path" > "$TERRAFORM_DIR/ami-path.txt"
    else
        log_error "AMI build failed"
        cat /tmp/${STACK}-ami-path.txt
        exit 1
    fi
}

upload_ami() {
    log_section "Uploading AMI to S3"

    local ami_path=$(cat "$TERRAFORM_DIR/ami-path.txt")
    local timestamp=$(date +%Y%m%d-%H%M%S)
    local s3_key="$S3_PREFIX/nixos-${STACK}-${timestamp}.vhd"

    log_info "Uploading to s3://$S3_BUCKET/$s3_key..."

    if aws s3 cp "$ami_path/nixos.vhd" "s3://$S3_BUCKET/$s3_key"; then
        log_success "Uploaded to S3"
        echo "$s3_key" > "$TERRAFORM_DIR/s3-key.txt"
    else
        log_error "S3 upload failed"
        exit 1
    fi
}

import_ami() {
    log_section "Importing AMI to EC2"

    local s3_key=$(cat "$TERRAFORM_DIR/s3-key.txt")

    # Create disk container JSON
    local disk_container=$(cat <<EOF
{
  "Description": "NixOS $STACK AMI",
  "Format": "VHD",
  "UserBucket": {
    "S3Bucket": "$S3_BUCKET",
    "S3Key": "$s3_key"
  }
}
EOF
)

    log_info "Starting snapshot import..."
    local import_task_id=$(aws ec2 import-snapshot \
        --region "$AWS_REGION" \
        --description "NixOS $STACK AMI" \
        --disk-container "$disk_container" \
        --query 'ImportTaskId' \
        --output text)

    log_info "Import task: $import_task_id"
    echo "$import_task_id" > "$TERRAFORM_DIR/import-task-id.txt"

    # Wait for import
    log_info "Waiting for snapshot import (this takes 10-20 minutes)..."
    local snapshot_id=""
    while true; do
        local status=$(aws ec2 describe-import-snapshot-tasks \
            --region "$AWS_REGION" \
            --import-task-ids "$import_task_id" \
            --query 'ImportSnapshotTasks[0].SnapshotTaskDetail.Status' \
            --output text)

        if [ "$status" = "completed" ]; then
            snapshot_id=$(aws ec2 describe-import-snapshot-tasks \
                --region "$AWS_REGION" \
                --import-task-ids "$import_task_id" \
                --query 'ImportSnapshotTasks[0].SnapshotTaskDetail.SnapshotId' \
                --output text)
            log_success "Snapshot imported: $snapshot_id"
            break
        elif [ "$status" = "active" ]; then
            local progress=$(aws ec2 describe-import-snapshot-tasks \
                --region "$AWS_REGION" \
                --import-task-ids "$import_task_id" \
                --query 'ImportSnapshotTasks[0].SnapshotTaskDetail.Progress' \
                --output text)
            log_info "Import progress: ${progress}%"
            sleep 30
        else
            log_error "Import failed with status: $status"
            exit 1
        fi
    done

    echo "$snapshot_id" > "$TERRAFORM_DIR/snapshot-id.txt"

    # Register AMI
    log_info "Registering AMI from snapshot..."
    local ami_id=$(aws ec2 register-image \
        --region "$AWS_REGION" \
        --name "nixos-${STACK}-$(date +%Y%m%d-%H%M%S)" \
        --description "NixOS $STACK AMI" \
        --architecture x86_64 \
        --root-device-name /dev/xvda \
        --block-device-mappings "DeviceName=/dev/xvda,Ebs={SnapshotId=$snapshot_id,VolumeType=gp3}" \
        --virtualization-type hvm \
        --ena-support \
        --query 'ImageId' \
        --output text)

    log_success "AMI registered: $ami_id"
    echo "$ami_id" > "$TERRAFORM_DIR/ami-id.txt"
}

update_terraform_vars() {
    if [ ! -f "$TERRAFORM_DIR/terraform.tfvars" ]; then
        return
    fi

    local ami_id=$(cat "$TERRAFORM_DIR/ami-id.txt")

    case "$STACK" in
        builder)
            sed -i.bak "s/builder_ami_id.*/builder_ami_id = \"$ami_id\"/" "$TERRAFORM_DIR/terraform.tfvars"
            ;;
        matrix)
            sed -i.bak "s/matrix_ami_id.*/matrix_ami_id = \"$ami_id\"/" "$TERRAFORM_DIR/terraform.tfvars"
            ;;
    esac

    log_success "Updated terraform.tfvars with new AMI ID"
}

main() {
    case "$STACK" in
        builder)
            TERRANIX_TARGET="tf-aws-builder-stack"
            ;;
        matrix)
            TERRANIX_TARGET="tf-aws-matrix-stack"
            ;;
        partners)
            TERRANIX_TARGET="tf-aws-partners-stack"
            ;;
        *)
            echo "Usage: $0 {builder|matrix|partners}"
            echo ""
            echo "Examples:"
            echo "  $0 builder    # Update builder infrastructure"
            echo "  $0 matrix     # Update matrix infrastructure"
            echo "  $0 partners   # Update partner access roles"
            exit 1
            ;;
    esac

    log_info "Updating $STACK infrastructure (no AMI rebuild)"

    # Create terraform directory
    mkdir -p "$TERRAFORM_DIR"

    # Build Terraform configuration
    log_info "Building Terraform configuration from Terranix..."
    cd "$PROJECT_ROOT"

    if nix build ".#$TERRANIX_TARGET" --out-link "$TERRAFORM_DIR/config"; then
        log_success "Terraform configuration generated"
    else
        log_error "Failed to generate Terraform configuration"
        exit 1
    fi

    # Copy config to terraform directory
    cd "$TERRAFORM_DIR"
    if [ -L config ] && [ -f config ]; then
        cp -L config config.tf.json
    elif [ -d config ]; then
        cp -r config/* .
    else
        log_error "Unexpected config format"
        exit 1
    fi

    # Initialize Terraform if needed
    if [ ! -d ".terraform" ]; then
        log_info "Initializing Terraform..."
        terraform init
    fi

    # Run terraform plan
    log_info "Planning Terraform changes..."
    terraform plan -out=tfplan

    # Prompt for apply
    echo ""
    read -p "Apply these changes? (yes/no): " confirm

    if [ "$confirm" = "yes" ]; then
        log_info "Applying Terraform configuration..."
        terraform apply tfplan
        log_success "Infrastructure updated successfully"
    else
        log_info "Deployment cancelled"
        exit 0
    fi
}

main
