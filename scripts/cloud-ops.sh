#!/usr/bin/env bash

# Cloud Operations Helper Script
# This script demonstrates the new cloud and infrastructure capabilities

set -euo pipefail

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

function print_header() {
    echo -e "${BLUE}===================================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}===================================================${NC}"
}

function print_success() {
    echo -e "${GREEN}✓${NC} $1"
}

function print_info() {
    echo -e "${YELLOW}ℹ${NC} $1"
}

function print_error() {
    echo -e "${RED}✗${NC} $1"
}

function show_usage() {
    cat << EOF
Cloud Operations Helper Script

Usage: $0 [command] [options]

Commands:
    build-ec2           Build EC2 AMI image
    build-gce           Build GCE image
    build-docker        Build Docker images
    deploy-terraform    Deploy infrastructure with Terraform
    deploy-system       Deploy to non-NixOS Linux with system-manager
    list               List all available builds

Options:
    -h, --help         Show this help message

Examples:
    # Build an EC2 AMI
    $0 build-ec2

    # Build Docker images
    $0 build-docker

    # Deploy AWS infrastructure
    $0 deploy-terraform aws

EOF
}

function detect_platform() {
    local platform=$(nix eval --impure --raw --expr 'builtins.currentSystem')
    echo "$platform"
}

function build_ec2() {
    print_header "Building EC2 AMI"

    local platform=$(detect_platform)

    if [[ "$platform" != *"linux"* ]]; then
        print_error "EC2 images can only be built on Linux systems"
        print_info "Current platform: $platform"
        print_info ""
        print_info "Options to build EC2 images from macOS:"
        echo "  1. Use a remote Linux builder"
        echo "  2. Use GitHub Actions or CI/CD"
        echo "  3. Run in a Docker container with Nix"
        echo "  4. Use a cloud build service"
        print_info ""
        print_info "See docs/guides/platform-compatibility.md for details"
        exit 1
    fi

    print_info "This will create an AMI that can be uploaded to AWS"
    cd "$REPO_ROOT"

    print_info "Building EC2 image..."
    nix build .#packages.x86_64-linux.ec2-image

    print_success "EC2 AMI built successfully!"
    print_info "Output location: ./result"
    print_info "To upload to AWS, use the AWS CLI or the create-ami.py script"
}

function build_gce() {
    print_header "Building GCE Image"

    local platform=$(detect_platform)

    if [[ "$platform" != *"linux"* ]]; then
        print_error "GCE images can only be built on Linux systems"
        print_info "Current platform: $platform"
        print_info ""
        print_info "Options to build GCE images from macOS:"
        echo "  1. Use a remote Linux builder"
        echo "  2. Use GitHub Actions or CI/CD"
        echo "  3. Run in a Docker container with Nix"
        echo "  4. Use a cloud build service"
        print_info ""
        print_info "See docs/guides/platform-compatibility.md for details"
        exit 1
    fi

    print_info "This will create a GCE image that can be uploaded to Google Cloud"
    cd "$REPO_ROOT"

    print_info "Building GCE image..."
    nix build .#packages.x86_64-linux.gce-image

    print_success "GCE image built successfully!"
    print_info "Output location: ./result"
    print_info "To upload to GCP:"
    echo "  1. tar -Sczf disk.raw.tar.gz result"
    echo "  2. gsutil cp disk.raw.tar.gz gs://your-bucket/"
    echo "  3. gcloud compute images create nixos-\$(date +%Y%m%d) --source-uri gs://your-bucket/disk.raw.tar.gz"
}

function build_docker() {
    print_header "Building Docker Images"

    cd "$REPO_ROOT"

    print_info "Building ledger-agent Docker image..."
    nix build .#ledger-agent-docker
    print_success "ledger-agent Docker image built"

    print_info "Building ai-clis Docker image..."
    nix build .#ai-clis-docker
    print_success "ai-clis Docker image built"

    print_info "Building dev-container..."
    nix build .#dev-container
    print_success "dev-container built"

    print_info "To load images into Docker:"
    echo "  ./result | docker load"

    print_info "To push to registry:"
    echo "  skopeo copy oci-archive:result docker://registry.example.com/image:tag"
}

function deploy_terraform() {
    local provider="${1:-}"
    local platform=$(detect_platform)

    if [[ -z "$provider" ]]; then
        print_error "Please specify provider: aws or gcp"
        exit 1
    fi

    print_header "Deploying $provider Infrastructure with Terraform"

    cd "$REPO_ROOT"

    case "$provider" in
        aws)
            print_info "Building AWS Terraform configuration..."
            nix build ".#packages.${platform}.tf-aws"
            ;;
        gcp)
            print_info "Building GCP Terraform configuration..."
            nix build ".#packages.${platform}.tf-gcp"
            ;;
        *)
            print_error "Unknown provider: $provider"
            exit 1
            ;;
    esac

    print_success "Terraform configuration built!"
    print_info "To deploy:"
    echo "  cd result"
    echo "  terraform init"
    echo "  terraform plan"
    echo "  terraform apply"
}

function deploy_system() {
    print_header "Deploying to Non-NixOS Linux with system-manager"

    cd "$REPO_ROOT"

    print_info "Building system configuration..."
    nix build .#systemConfigs.default

    print_success "System configuration built!"
    print_info "To deploy to a remote host:"
    echo "  nix run github:numtide/system-manager -- switch --flake .#default"
}

function list_builds() {
    print_header "Available Builds"

    local platform=$(detect_platform)
    print_info "Current platform: ${BLUE}$platform${NC}"
    echo ""

    echo -e "${GREEN}Cloud Images:${NC}"
    if [[ "$platform" == *"linux"* ]]; then
        echo "  ✅ packages.x86_64-linux.ec2-image     - AWS EC2 AMI"
        echo "  ✅ packages.x86_64-linux.gce-image     - Google Cloud GCE image"
        echo "  ✅ packages.aarch64-linux.ec2-image-arm - ARM-based EC2 AMI"
    else
        echo "  ❌ packages.x86_64-linux.ec2-image     - AWS EC2 AMI ${YELLOW}(Linux only)${NC}"
        echo "  ❌ packages.x86_64-linux.gce-image     - Google Cloud GCE image ${YELLOW}(Linux only)${NC}"
        echo "  ❌ packages.aarch64-linux.ec2-image-arm - ARM-based EC2 AMI ${YELLOW}(Linux only)${NC}"
    fi

    echo -e "\n${GREEN}Docker Images:${NC} ${BLUE}(all platforms)${NC}"
    echo "  ✅ ledger-agent-docker - Ledger agent container"
    echo "  ✅ ai-clis-docker     - AI CLI tools container"
    echo "  ✅ dev-container      - Development environment container"

    echo -e "\n${GREEN}Infrastructure:${NC} ${BLUE}(all platforms)${NC}"
    echo "  ✅ packages.${platform}.tf-aws  - AWS infrastructure (Terraform)"
    echo "  ✅ packages.${platform}.tf-gcp  - GCP infrastructure (Terraform)"

    echo -e "\n${GREEN}System Management:${NC}"
    echo "  ✅ systemConfigs.default - System-manager configuration"

    echo -e "\n${GREEN}Applications:${NC} ${BLUE}(platform native)${NC}"
    echo "  ✅ ai-clis           - AI CLI tools"
    echo "  ✅ ledger-agent      - Ledger hardware wallet agent"
    echo "  ✅ ledger-ssh-agent  - SSH agent for Ledger"

    echo ""
    print_info "See docs/guides/platform-compatibility.md for cross-platform build options"
}

# Main script logic
case "${1:-}" in
    build-ec2)
        build_ec2
        ;;
    build-gce)
        build_gce
        ;;
    build-docker)
        build_docker
        ;;
    deploy-terraform)
        deploy_terraform "${2:-}"
        ;;
    deploy-system)
        deploy_system
        ;;
    list)
        list_builds
        ;;
    -h|--help|"")
        show_usage
        ;;
    *)
        print_error "Unknown command: $1"
        show_usage
        exit 1
        ;;
esac