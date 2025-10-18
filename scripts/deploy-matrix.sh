#!/usr/bin/env bash
# Deploy Matrix Homeserver to AWS EC2
# Similar to deploy-builder.sh but for Matrix homeserver
#
# Usage:
#   MATRIX_AMI_ID=ami-xxx MATRIX_DOMAIN=example.com ./scripts/deploy-matrix.sh
#
# Environment Variables:
#   MATRIX_AMI_ID             - AMI ID for Matrix server (required)
#   MATRIX_DOMAIN             - Your domain name (required)
#   MATRIX_ZONE_ID            - Route 53 hosted zone ID (required if using DNS)
#   MATRIX_SSH_PUBLIC_KEY     - SSH public key for access (optional, can bake in AMI)
#   TERRAFORM_STATE_BUCKET    - S3 bucket for Terraform state (default: wikigen-terraform-state)
#   AWS_REGION                - AWS region (default: us-west-2)

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TERRAFORM_DIR="$PROJECT_ROOT/terraform-matrix"
TERRAFORM_STATE_BUCKET="${TERRAFORM_STATE_BUCKET:-wikigen-terraform-state}"
AWS_REGION="${AWS_REGION:-us-west-2}"

# Required variables
MATRIX_AMI_ID="${MATRIX_AMI_ID:-}"
MATRIX_DOMAIN="${MATRIX_DOMAIN:-}"
MATRIX_ZONE_ID="${MATRIX_ZONE_ID:-}"
MATRIX_SSH_PUBLIC_KEY="${MATRIX_SSH_PUBLIC_KEY:-}"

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

    if [ -z "$MATRIX_AMI_ID" ]; then
        log_error "MATRIX_AMI_ID environment variable is required"
        log_info "Build Matrix AMI with: nix build .#packages.x86_64-linux.ec2-matrix-image"
        exit 1
    fi

    if [ -z "$MATRIX_DOMAIN" ]; then
        log_error "MATRIX_DOMAIN environment variable is required"
        log_info "Example: export MATRIX_DOMAIN=example.com"
        exit 1
    fi

    log_success "Matrix AMI ID: $MATRIX_AMI_ID"
    log_success "Matrix Domain: $MATRIX_DOMAIN"

    # Check AWS credentials
    if ! aws sts get-caller-identity &> /dev/null; then
        log_error "AWS credentials not configured"
        exit 1
    fi

    log_success "AWS credentials configured"
}

generate_terraform() {
    log_section "2. Generating Terraform Configuration"

    cd "$PROJECT_ROOT"

    log_info "Building Terraform configuration from Terranix..."
    if nix build .#tf-aws-matrix-stack --out-link "$TERRAFORM_DIR/config"; then
        log_success "Terraform configuration generated"
    else
        log_error "Failed to generate Terraform configuration"
        exit 1
    fi

    # Create terraform.tfvars
    cat > "$TERRAFORM_DIR/terraform.tfvars" <<EOF
# Matrix Server Terraform Variables
# Generated on $(date)

matrix_ami_id          = "$MATRIX_AMI_ID"
matrix_domain          = "$MATRIX_DOMAIN"
matrix_instance_type   = "t3.medium"
matrix_volume_size     = 50
matrix_ssh_public_key  = "$MATRIX_SSH_PUBLIC_KEY"
EOF

    # Add zone ID if provided
    if [ -n "$MATRIX_ZONE_ID" ]; then
        echo "matrix_zone_id         = \"$MATRIX_ZONE_ID\"" >> "$TERRAFORM_DIR/terraform.tfvars"
    fi

    log_success "Created terraform.tfvars"
}

apply_terraform() {
    log_section "3. Deploying Infrastructure with Terraform"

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
    if terraform init; then
        log_success "Terraform initialized"
    else
        log_error "Terraform initialization failed"
        exit 1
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
    echo ""

    mkdir -p "$TERRAFORM_DIR"

    check_prerequisites
    generate_terraform
    apply_terraform
    print_summary
}

main
