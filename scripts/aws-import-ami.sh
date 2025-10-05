#!/usr/bin/env bash
# Helper script to import NixOS image as AWS AMI

set -e

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Check arguments
if [ "$#" -lt 1 ]; then
    echo "Usage: $0 <image-path> [s3-bucket] [ami-name]"
    echo ""
    echo "Examples:"
    echo "  $0 ./result/nixos.vhd my-ami-bucket my-nixos-ami"
    echo "  $0 /nix/store/.../nixos.vhd"
    echo ""
    exit 1
fi

IMAGE_PATH="$1"
S3_BUCKET="${2:-nixos-ami-imports-$(date +%s)}"
AMI_NAME="${3:-nixos-ec2-$(date +%Y%m%d-%H%M%S)}"
IMAGE_NAME="$(basename $IMAGE_PATH)"

# Validate image exists
if [ ! -f "$IMAGE_PATH" ]; then
    echo "Error: Image not found at $IMAGE_PATH"
    exit 1
fi

# Check AWS CLI
if ! command -v aws &> /dev/null; then
    echo "Error: AWS CLI not installed. Run: brew install awscli"
    exit 1
fi

echo -e "${GREEN}Importing NixOS AMI to AWS${NC}"
echo "Image: $IMAGE_PATH"
echo "Bucket: s3://$S3_BUCKET"
echo "AMI Name: $AMI_NAME"
echo ""

# Create S3 bucket if needed
echo -e "${YELLOW}Creating S3 bucket...${NC}"
aws s3api create-bucket \
    --bucket "$S3_BUCKET" \
    --region us-east-1 \
    2>/dev/null || echo "Bucket may already exist"

# Upload image to S3
echo -e "${YELLOW}Uploading image to S3...${NC}"
aws s3 cp "$IMAGE_PATH" "s3://$S3_BUCKET/$IMAGE_NAME" \
    --region us-east-1

# Create import manifest
echo -e "${YELLOW}Creating import manifest...${NC}"
cat > /tmp/import-ami.json <<EOF
{
    "Description": "$AMI_NAME",
    "Format": "VHD",
    "Url": "s3://$S3_BUCKET/$IMAGE_NAME"
}
EOF

# Create VM import role if it doesn't exist
echo -e "${YELLOW}Ensuring VM import role exists...${NC}"
cat > /tmp/trust-policy.json <<'EOF'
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

cat > /tmp/role-policy.json <<EOF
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
            "arn:aws:s3:::$S3_BUCKET",
            "arn:aws:s3:::$S3_BUCKET/*"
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

# Try to create the role (ignore if exists)
aws iam create-role \
    --role-name vmimport \
    --assume-role-policy-document file:///tmp/trust-policy.json \
    2>/dev/null || true

aws iam put-role-policy \
    --role-name vmimport \
    --policy-name vmimport \
    --policy-document file:///tmp/role-policy.json

# Import the image
echo -e "${YELLOW}Starting AMI import...${NC}"
IMPORT_TASK=$(aws ec2 import-image \
    --description "$AMI_NAME" \
    --disk-containers file:///tmp/import-ami.json \
    --region us-east-1 \
    --output json)

IMPORT_TASK_ID=$(echo "$IMPORT_TASK" | jq -r '.ImportTaskId')

echo -e "${GREEN}Import started!${NC}"
echo "Task ID: $IMPORT_TASK_ID"
echo ""
echo "Monitor progress with:"
echo "  aws ec2 describe-import-image-tasks --import-task-ids $IMPORT_TASK_ID"
echo ""
echo "This will take 10-30 minutes. The AMI ID will appear when complete."

# Optional: Wait and monitor
read -p "Monitor import progress? (y/n) " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    while true; do
        STATUS=$(aws ec2 describe-import-image-tasks \
            --import-task-ids "$IMPORT_TASK_ID" \
            --query 'ImportImageTasks[0].Status' \
            --output text)

        echo "Status: $STATUS"

        if [ "$STATUS" = "completed" ]; then
            AMI_ID=$(aws ec2 describe-import-image-tasks \
                --import-task-ids "$IMPORT_TASK_ID" \
                --query 'ImportImageTasks[0].ImageId' \
                --output text)
            echo -e "${GREEN}✅ Import complete!${NC}"
            echo "AMI ID: $AMI_ID"
            echo ""
            echo "Launch an instance with:"
            echo "  aws ec2 run-instances --image-id $AMI_ID --instance-type t3.micro"
            break
        elif [ "$STATUS" = "deleted" ] || [ "$STATUS" = "deleting" ]; then
            echo "❌ Import failed or was cancelled"
            exit 1
        fi

        sleep 30
    done
fi

# Cleanup
rm -f /tmp/import-ami.json /tmp/trust-policy.json /tmp/role-policy.json