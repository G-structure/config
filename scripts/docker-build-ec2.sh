#!/usr/bin/env bash
# Build EC2 AMI using Docker

set -e

echo "Building EC2 AMI with Docker..."

# Create a temporary directory for the output
OUTPUT_DIR="$(pwd)/result-ec2-image"
mkdir -p "$OUTPUT_DIR"

# Run the build in a Docker container
docker run --rm \
    --platform linux/amd64 \
    -v "$(pwd)":/workspace:ro \
    -v "$OUTPUT_DIR":/output \
    -w /workspace \
    nixos/nix:latest \
    sh -c "
        nix build --extra-experimental-features 'nix-command flakes' \
            --no-link \
            --print-out-paths \
            .#packages.x86_64-linux.ec2-image \
            && cp -rL \$(nix build --no-link --print-out-paths .#packages.x86_64-linux.ec2-image)/* /output/
    "

echo "Build complete! AMI image saved to: $OUTPUT_DIR"
echo ""
echo "Next steps:"
echo "1. Upload the image to S3: aws s3 cp $OUTPUT_DIR/*.vhd s3://your-bucket/"
echo "2. Import as AMI: aws ec2 import-image --disk-containers file://import.json"