#!/usr/bin/env bash
# Update Infrastructure Without AMI Rebuild
# Quick updates for Terraform changes (security groups, IAM, tags, etc.)
# Use this when you don't need to rebuild the AMI
#
# Usage:
#   ./scripts/update-infra.sh builder    # Update builder stack
#   ./scripts/update-infra.sh matrix     # Update matrix stack
#   ./scripts/update-infra.sh partners   # Update partners stack
#
# This script:
# 1. Builds the Terraform configuration from Terranix
# 2. Runs terraform plan to review changes
# 3. Optionally runs terraform apply

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Parse arguments
STACK="${1:-builder}"
TERRAFORM_DIR="$PROJECT_ROOT/terraform-$STACK"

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
