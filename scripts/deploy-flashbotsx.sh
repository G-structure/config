#!/usr/bin/env bash
# Deploy Cross-Account IAM Role for Flashbotsx
# Allows flashbotsx (AWS account 545009857598) to create and manage
# S3 buckets with prefix "partner-flashbotsx-*" in your account
#
# Usage:
#   FLASHBOTSX_EXTERNAL_ID=your-secret-id ./scripts/deploy-flashbotsx.sh
#
# Environment Variables:
#   FLASHBOTSX_EXTERNAL_ID    - External ID shared with flashbotsx (required, keep secret)
#   AWS_REGION                - AWS region (default: us-west-2)

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TERRAFORM_DIR="$PROJECT_ROOT/terraform/terraform-partners"
AWS_REGION="${AWS_REGION:-us-west-2}"

# Required: External ID (shared secret with flashbotsx)
FLASHBOTSX_EXTERNAL_ID="${FLASHBOTSX_EXTERNAL_ID:-}"

# Flashbotsx AWS account ID (set as default in terranix config)
FLASHBOTSX_ACCOUNT_ID="545009857598"

# Colors
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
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

check_prerequisites() {
    if [ -z "$FLASHBOTSX_EXTERNAL_ID" ]; then
        log_error "FLASHBOTSX_EXTERNAL_ID environment variable is required"
        log_info "This is a shared secret between you and flashbotsx"
        log_info "Usage: FLASHBOTSX_EXTERNAL_ID=secret ./scripts/deploy-flashbotsx.sh"
        exit 1
    fi

    log_success "External ID configured (keeping secret)"
    log_success "Flashbotsx Account ID: $FLASHBOTSX_ACCOUNT_ID"

    # Check AWS credentials
    if ! aws sts get-caller-identity &> /dev/null; then
        log_error "AWS credentials not configured"
        exit 1
    fi

    local aws_account_id=$(aws sts get-caller-identity --query Account --output text)
    log_success "Your AWS Account ID: $aws_account_id"
}

generate_terraform() {
    log_info "Building Terraform configuration from Terranix..."
    cd "$PROJECT_ROOT"

    if nix build .#tf-aws-partners-stack --out-link "$TERRAFORM_DIR/config"; then
        log_success "Terraform configuration generated"
    else
        log_error "Failed to generate Terraform configuration"
        exit 1
    fi

    # Create terraform.tfvars
    cat > "$TERRAFORM_DIR/terraform.tfvars" <<EOF
# Flashbotsx Cross-Account IAM Role Configuration
# Generated on $(date)

flashbotsx_account_id  = "$FLASHBOTSX_ACCOUNT_ID"
flashbotsx_external_id = "$FLASHBOTSX_EXTERNAL_ID"
flashbotsx_bucket_prefix = "partner-flashbotsx-"
allowed_region = "$AWS_REGION"
EOF

    log_success "Created terraform.tfvars"
}

deploy_terraform() {
    log_info "Deploying cross-account IAM role..."
    cd "$TERRAFORM_DIR"

    # Copy config
    if [ -L config ] && [ -f config ]; then
        cp -L config config.tf.json
    elif [ -d config ]; then
        cp -r config/* .
    else
        log_error "Unexpected config format"
        exit 1
    fi

    # Initialize
    if [ ! -d ".terraform" ]; then
        log_info "Initializing Terraform..."
        terraform init
    fi

    # Plan
    log_info "Planning Terraform changes..."
    terraform plan -out=tfplan

    # Apply
    echo ""
    read -p "Apply these changes? (yes/no): " confirm

    if [ "$confirm" = "yes" ]; then
        terraform apply tfplan
        log_success "Cross-account role deployed"
    else
        log_info "Deployment cancelled"
        exit 0
    fi
}

print_summary() {
    cd "$TERRAFORM_DIR"
    local role_arn=$(terraform output -raw flashbotsx_role_arn 2>/dev/null || echo "N/A")
    local bucket_prefix=$(terraform output -raw flashbotsx_bucket_prefix 2>/dev/null || echo "partner-flashbotsx-")

    cat <<EOF

${GREEN}✓ Flashbotsx Cross-Account Role Deployed!${NC}

${BLUE}Role Information:${NC}
  Role ARN:        $role_arn
  Account ID:      $FLASHBOTSX_ACCOUNT_ID
  Bucket Prefix:   $bucket_prefix
  Region:          $AWS_REGION

${BLUE}Share with Flashbotsx Team:${NC}
  1. Role ARN: $role_arn
  2. External ID: $FLASHBOTSX_EXTERNAL_ID (keep this secret!)
  3. Bucket prefix: $bucket_prefix

${BLUE}How Flashbotsx Uses This:${NC}

# 1. Assume the role:
aws sts assume-role \\
  --role-arn $role_arn \\
  --role-session-name flashbotsx-logs \\
  --external-id $FLASHBOTSX_EXTERNAL_ID

# 2. Export temporary credentials (from output above):
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
export AWS_SESSION_TOKEN=...

# 3. Create S3 buckets (must start with $bucket_prefix):
aws s3api create-bucket \\
  --bucket ${bucket_prefix}logs-prod \\
  --region $AWS_REGION \\
  --create-bucket-configuration LocationConstraint=$AWS_REGION \\
  --object-ownership BucketOwnerEnforced

# 4. Upload/download files:
aws s3 cp file.log s3://${bucket_prefix}logs-prod/
aws s3 ls s3://${bucket_prefix}logs-prod/

${YELLOW}Security Notes:${NC}
  - Flashbotsx can ONLY create buckets starting with: $bucket_prefix
  - Buckets must be in region: $AWS_REGION
  - All objects are owned by YOUR account (BucketOwnerEnforced)
  - External ID prevents "confused deputy" attacks
  - No long-lived credentials are shared

EOF
}

main() {
    log_info "Flashbotsx Cross-Account IAM Role Deployment"
    echo ""

    mkdir -p "$TERRAFORM_DIR"

    check_prerequisites
    generate_terraform
    deploy_terraform
    print_summary
}

main
