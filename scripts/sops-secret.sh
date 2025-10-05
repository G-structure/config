#!/usr/bin/env bash
# Manage SOPS secrets programmatically
#
# This script allows you to add/update/generate secrets in the encrypted SOPS file
# without manually editing it.
#
# Usage:
#   sops-secret.sh set <key.path> <value>           # Set a secret value
#   sops-secret.sh set-file <key.path> <file>       # Set secret from file content
#   sops-secret.sh generate-ssh <key.path> [type]   # Generate SSH key pair
#   sops-secret.sh get <key.path>                   # Get a secret value (decrypted)
#   sops-secret.sh delete <key.path>                # Delete a secret
#
# Examples:
#   sops-secret.sh set aws.access_key AKIAIOSFODNN7EXAMPLE
#   sops-secret.sh set-file builder.ssh_private_key ./builder_ed25519
#   sops-secret.sh generate-ssh builder.ssh_key ed25519
#   sops-secret.sh get aws.access_key
#   sops-secret.sh delete old.secret

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SECRETS_DIR="$REPO_ROOT/nix/secrets"
SECRETS_FILE="$SECRETS_DIR/secrets.yaml"
TEMP_DIR=$(mktemp -d)

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Cleanup on exit
trap 'rm -rf "$TEMP_DIR"' EXIT

# Ensure GNUPGHOME is set
export GNUPGHOME="$HOME/.gnupg-ledger"
if [ -z "${GNUPGHOME:-}" ]; then
    export GNUPGHOME="$HOME/.gnupg-ledger"
    echo -e "${YELLOW}ℹ️  GNUPGHOME not set, using: $GNUPGHOME${NC}"
fi

# Check if yq is available
if ! command -v yq &> /dev/null; then
    echo -e "${RED}❌ Error: 'yq' is required but not installed.${NC}"
    echo "Install with: nix-env -iA nixpkgs.yq-go"
    exit 1
fi

# Check if secrets file exists
if [ ! -f "$SECRETS_FILE" ]; then
    echo -e "${RED}❌ Secrets file not found: $SECRETS_FILE${NC}"
    echo "Run: scripts/init-sops.sh"
    exit 1
fi

usage() {
    echo "Usage: $(basename "$0") <command> [args]"
    echo ""
    echo "Commands:"
    echo "  set <key.path> <value>           Set a secret value"
    echo "  set-file <key.path> <file>       Set secret from file content"
    echo "  generate-ssh <key.path> [type]   Generate SSH key pair (default: ed25519)"
    echo "  get <key.path>                   Get a secret value (decrypted)"
    echo "  delete <key.path>                Delete a secret"
    echo ""
    echo "Examples:"
    echo "  $(basename "$0") set aws.access_key AKIAIOSFODNN7EXAMPLE"
    echo "  $(basename "$0") set-file builder.ssh_private /path/to/key"
    echo "  $(basename "$0") generate-ssh builder.ssh_key ed25519"
    echo "  $(basename "$0") get aws.access_key"
    echo "  $(basename "$0") delete old.secret"
    exit 1
}

# Decrypt secrets to temp file
decrypt_secrets() {
    local temp_file="$1"
    echo -e "${BLUE}🔓 Decrypting secrets (confirm on Ledger)...${NC}"
    if ! sops -d "$SECRETS_FILE" > "$temp_file" 2>/dev/null; then
        echo -e "${RED}❌ Failed to decrypt secrets${NC}"
        exit 1
    fi
    echo -e "${GREEN}✓${NC} Decrypted"
}

# Encrypt secrets from temp file
encrypt_secrets() {
    local temp_file="$1"
    echo -e "${BLUE}🔐 Encrypting secrets (confirm on Ledger)...${NC}"
    if ! sops -e "$temp_file" > "$SECRETS_FILE" 2>/dev/null; then
        echo -e "${RED}❌ Failed to encrypt secrets${NC}"
        exit 1
    fi
    echo -e "${GREEN}✓${NC} Encrypted"
}

# Set a secret value
cmd_set() {
    local key="$1"
    local value="$2"
    local temp_decrypted="$TEMP_DIR/secrets.yaml"
    local temp_updated="$TEMP_DIR/secrets_updated.yaml"

    decrypt_secrets "$temp_decrypted"

    # Check if key exists
    if yq eval ".$key" "$temp_decrypted" &>/dev/null && [ "$(yq eval ".$key" "$temp_decrypted")" != "null" ]; then
        echo -e "${YELLOW}⚠️  Key '$key' already exists with value: $(yq eval ".$key" "$temp_decrypted")${NC}"
        read -p "Overwrite? (yes/no): " -r
        if [[ ! $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
            echo "Aborted."
            exit 0
        fi
    fi

    # Set the value
    yq eval ".$key = \"$value\"" "$temp_decrypted" > "$temp_updated"

    encrypt_secrets "$temp_updated"

    echo -e "${GREEN}✅ Secret '$key' set successfully${NC}"
}

# Set a secret from file
cmd_set_file() {
    local key="$1"
    local file="$2"

    if [ ! -f "$file" ]; then
        echo -e "${RED}❌ File not found: $file${NC}"
        exit 1
    fi

    local value
    value=$(cat "$file")

    cmd_set "$key" "$value"
}

# Generate SSH key pair
cmd_generate_ssh() {
    local key_prefix="$1"
    local key_type="${2:-ed25519}"
    local temp_key="$TEMP_DIR/ssh_key"
    local temp_decrypted="$TEMP_DIR/secrets.yaml"
    local temp_updated="$TEMP_DIR/secrets_updated.yaml"

    echo -e "${BLUE}🔑 Generating SSH key pair (type: $key_type)...${NC}"

    # Generate SSH key
    ssh-keygen -t "$key_type" -f "$temp_key" -N "" -C "generated-by-sops-secret" >/dev/null 2>&1

    echo -e "${GREEN}✓${NC} SSH key generated"

    decrypt_secrets "$temp_decrypted"

    # Check if keys exist
    if yq eval ".${key_prefix}_private" "$temp_decrypted" &>/dev/null && [ "$(yq eval ".${key_prefix}_private" "$temp_decrypted")" != "null" ]; then
        echo -e "${YELLOW}⚠️  SSH keys already exist for '$key_prefix'${NC}"
        read -p "Overwrite? (yes/no): " -r
        if [[ ! $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
            echo "Aborted."
            exit 0
        fi
    fi

    # Read keys
    local private_key
    local public_key
    private_key=$(cat "$temp_key")
    public_key=$(cat "${temp_key}.pub")

    # Set both keys
    yq eval ".${key_prefix}_private = \"$private_key\"" "$temp_decrypted" | \
    yq eval ".${key_prefix}_public = \"$public_key\"" > "$temp_updated"

    encrypt_secrets "$temp_updated"

    echo -e "${GREEN}✅ SSH key pair stored:${NC}"
    echo -e "  Private: ${key_prefix}_private"
    echo -e "  Public:  ${key_prefix}_public"
    echo ""
    echo -e "${YELLOW}Public key:${NC}"
    echo "$public_key"
}

# Get a secret value
cmd_get() {
    local key="$1"
    local temp_decrypted="$TEMP_DIR/secrets.yaml"

    decrypt_secrets "$temp_decrypted"

    local value
    value=$(yq eval ".$key" "$temp_decrypted")

    if [ "$value" = "null" ]; then
        echo -e "${RED}❌ Key not found: $key${NC}"
        exit 1
    fi

    echo "$value"
}

# Delete a secret
cmd_delete() {
    local key="$1"
    local temp_decrypted="$TEMP_DIR/secrets.yaml"
    local temp_updated="$TEMP_DIR/secrets_updated.yaml"

    decrypt_secrets "$temp_decrypted"

    local value
    value=$(yq eval ".$key" "$temp_decrypted")

    if [ "$value" = "null" ]; then
        echo -e "${YELLOW}⚠️  Key not found: $key${NC}"
        exit 0
    fi

    echo -e "${YELLOW}⚠️  Deleting key '$key' with value: $value${NC}"
    read -p "Continue? (yes/no): " -r
    if [[ ! $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
        echo "Aborted."
        exit 0
    fi

    yq eval "del(.$key)" "$temp_decrypted" > "$temp_updated"

    encrypt_secrets "$temp_updated"

    echo -e "${GREEN}✅ Secret '$key' deleted${NC}"
}

# Main command dispatcher
case "${1:-}" in
    set)
        [ $# -eq 3 ] || usage
        cmd_set "$2" "$3"
        ;;
    set-file)
        [ $# -eq 3 ] || usage
        cmd_set_file "$2" "$3"
        ;;
    generate-ssh)
        [ $# -ge 2 ] || usage
        cmd_generate_ssh "$2" "${3:-ed25519}"
        ;;
    get)
        [ $# -eq 2 ] || usage
        cmd_get "$2"
        ;;
    delete)
        [ $# -eq 2 ] || usage
        cmd_delete "$2"
        ;;
    *)
        usage
        ;;
esac
