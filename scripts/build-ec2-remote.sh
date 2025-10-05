#!/usr/bin/env bash
# Build EC2 AMI using remote Linux builder VM

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}Building EC2 AMI via Linux Builder VM...${NC}"

# Configuration
BUILDER_HOST="builder@linux-builder"
REMOTE_DIR="/home/builder/config-build"
LOCAL_DIR="$(pwd)"

# Function to check if Linux builder is running
check_builder() {
    if ! ssh -o ConnectTimeout=5 $BUILDER_HOST "echo 'Builder VM is running'" &>/dev/null; then
        echo -e "${YELLOW}Linux builder VM not running. Starting it...${NC}"
        nix run nixpkgs#darwin.linux-builder &
        sleep 10

        # Wait for SSH to be ready
        while ! ssh -o ConnectTimeout=5 $BUILDER_HOST "echo 'Ready'" &>/dev/null; do
            echo "Waiting for Linux builder to start..."
            sleep 5
        done
    fi
}

# Function to sync config to builder
sync_config() {
    echo -e "${YELLOW}Syncing configuration to builder VM...${NC}"
    ssh $BUILDER_HOST "mkdir -p $REMOTE_DIR"

    # Use rsync for efficient copying (excludes .git and other large files)
    rsync -av --delete \
        --exclude='.git' \
        --exclude='result*' \
        --exclude='*.qcow2' \
        --exclude='node_modules' \
        --exclude='site' \
        --exclude='extern' \
        "$LOCAL_DIR/" "$BUILDER_HOST:$REMOTE_DIR/"
}

# Function to build the EC2 image
build_image() {
    echo -e "${YELLOW}Building EC2 image on Linux builder...${NC}"

    ssh $BUILDER_HOST bash << 'EOF'
        cd /home/builder/config-build

        # Build the EC2 image
        nix build \
            --extra-experimental-features "nix-command flakes" \
            .#packages.x86_64-linux.ec2-image \
            --no-link \
            --print-out-paths
EOF
}

# Function to copy result back
copy_result() {
    echo -e "${YELLOW}Getting build result path...${NC}"

    # Get the store path of the built image
    STORE_PATH=$(ssh $BUILDER_HOST "cd $REMOTE_DIR && nix build --extra-experimental-features 'nix-command flakes' .#packages.x86_64-linux.ec2-image --no-link --print-out-paths 2>/dev/null")

    if [ -n "$STORE_PATH" ]; then
        echo -e "${GREEN}Build successful!${NC}"
        echo "Store path: $STORE_PATH"

        # Get image info
        ssh $BUILDER_HOST "ls -lh $STORE_PATH/"

        echo ""
        echo -e "${GREEN}EC2 AMI image built successfully!${NC}"
        echo ""
        echo "To copy the image locally:"
        echo "  scp $BUILDER_HOST:$STORE_PATH/*.vhd ./ec2-image.vhd"
        echo ""
        echo "To upload to AWS:"
        echo "  1. Upload to S3: aws s3 cp ./ec2-image.vhd s3://your-bucket/"
        echo "  2. Import as AMI: aws ec2 import-image --description 'NixOS EC2' --disk-containers file://import.json"
    else
        echo -e "${RED}Build failed or no output path found${NC}"
        exit 1
    fi
}

# Main execution
main() {
    check_builder
    sync_config
    build_image
    copy_result
}

# Parse arguments
case "${1:-}" in
    --copy-local)
        # After building, copy the image to local directory
        main
        STORE_PATH=$(ssh $BUILDER_HOST "cd $REMOTE_DIR && nix build --extra-experimental-features 'nix-command flakes' .#packages.x86_64-linux.ec2-image --no-link --print-out-paths 2>/dev/null")
        echo -e "${YELLOW}Copying image to local directory...${NC}"
        mkdir -p ./result-ec2
        scp "$BUILDER_HOST:$STORE_PATH/*" ./result-ec2/
        echo -e "${GREEN}Image copied to ./result-ec2/${NC}"
        ;;
    --help|-h)
        echo "Usage: $0 [OPTIONS]"
        echo ""
        echo "Build EC2 AMI using remote Linux builder VM"
        echo ""
        echo "Options:"
        echo "  --copy-local    Copy the built image to local directory after building"
        echo "  --help, -h      Show this help message"
        echo ""
        echo "The script will:"
        echo "  1. Start the Linux builder VM if not running"
        echo "  2. Sync your config to the VM"
        echo "  3. Build the EC2 image"
        echo "  4. Show you how to retrieve/upload the image"
        ;;
    *)
        main
        ;;
esac