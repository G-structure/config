#!/usr/bin/env bash
# Initialize SOPS secrets management from scratch
#
# This script:
# 1. Sets up GNUPGHOME for Ledger GPG
# 2. Copies the example secrets file
# 3. Initializes encryption with SOPS
#
# Requirements:
# - Ledger device connected and unlocked
# - SSH/GPG Agent app running on Ledger
# - GNUPGHOME configured (or will be set here)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SECRETS_DIR="$REPO_ROOT/nix/secrets"
SECRETS_FILE="$SECRETS_DIR/secrets.yaml"
EXAMPLE_FILE="$SECRETS_DIR/secrets.yaml.example"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}🔐 Initializing SOPS secrets management${NC}"
echo ""

# Set GNUPGHOME
export GNUPGHOME="$HOME/.gnupg-ledger"
echo -e "${GREEN}✓${NC} GNUPGHOME set to: $GNUPGHOME"

# Check if GPG key exists
if ! gpg --list-keys D2A7EC63E350CC488197CB2ED369B07E00FB233E &>/dev/null; then
    echo -e "${RED}❌ Ledger GPG key not found in $GNUPGHOME${NC}"
    echo "Please ensure your Ledger is set up with GPG keys."
    exit 1
fi

echo -e "${GREEN}✓${NC} Ledger GPG key found"

# Check if secrets.yaml already exists
if [ -f "$SECRETS_FILE" ]; then
    echo -e "${YELLOW}⚠️  Warning: $SECRETS_FILE already exists${NC}"
    read -p "Do you want to overwrite it? (yes/no): " -r
    if [[ ! $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
        echo "Aborted."
        exit 0
    fi
    echo -e "${YELLOW}Backing up existing file to ${SECRETS_FILE}.backup${NC}"
    cp "$SECRETS_FILE" "${SECRETS_FILE}.backup"
fi

# Copy example file
echo -e "${GREEN}✓${NC} Copying example secrets file..."
cp "$EXAMPLE_FILE" "$SECRETS_FILE"

# Initialize encryption
echo ""
echo -e "${YELLOW}⏳ Initializing SOPS encryption...${NC}"
echo -e "${YELLOW}📱 Please confirm on your Ledger device within 10 seconds${NC}"
echo ""

if sops -e -i "$SECRETS_FILE"; then
    echo ""
    echo -e "${GREEN}✅ Success! Secrets file initialized and encrypted${NC}"
    echo ""
    echo -e "${GREEN}Next steps:${NC}"
    echo -e "1. Edit secrets: ${YELLOW}sops $SECRETS_FILE${NC}"
    echo -e "2. Add GNUPGHOME to your shell config:"
    echo -e "   ${YELLOW}echo 'export GNUPGHOME=~/.gnupg-ledger' >> ~/.zshrc${NC}"
    echo -e "3. Reload shell: ${YELLOW}source ~/.zshrc${NC}"
else
    echo ""
    echo -e "${RED}❌ Failed to initialize encryption${NC}"
    echo -e "Common issues:"
    echo -e "- Ledger not confirmed within 10 seconds"
    echo -e "- SSH/GPG Agent app not running on Ledger"
    echo -e "- ledger-gpg-agent service not running"
    exit 1
fi
