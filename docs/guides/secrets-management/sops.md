---
title: SOPS Secret Management with Ledger
---


This guide explains how to use SOPS (Secrets OPerationS) for secure secret management in your Nix configuration, using your Ledger hardware wallet for encryption and decryption.

## Overview

**SOPS** is a tool for managing secrets in Git repositories. It encrypts files using GPG, age, or cloud KMS, allowing you to safely commit encrypted secrets to version control.

### Why SOPS?

- **Git-friendly**: Encrypted secrets can be safely committed to repositories
- **Hardware security**: Uses your Ledger GPG key for encryption/decryption
- **Declarative**: Integrates with Nix for reproducible secret deployment
- **Selective encryption**: Only encrypts values, not keys (readable structure)
- **Multi-format**: Supports YAML, JSON, ENV, INI, and binary files

### Security Model

In this configuration:
- **Encryption key**: Stored on Ledger hardware (never exposed to computer)
- **Physical confirmation**: Every decrypt operation requires Ledger button press
- **Git safety**: Only encrypted data is committed to repository
- **Backup**: Keys recoverable via Ledger's 24-word recovery phrase

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                        Your Workflow                        │
├─────────────────────────────────────────────────────────────┤
│  1. Edit secret: sops secrets.yaml                          │
│  2. SOPS decrypts using Ledger GPG key                      │
│  3. Opens in editor (plaintext in memory only)              │
│  4. You save changes                                        │
│  5. SOPS re-encrypts with Ledger GPG key                    │
│  6. Safe to commit encrypted file                           │
└─────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────┐
│                    Encryption Flow                          │
├─────────────────────────────────────────────────────────────┤
│                                                             │
│  Plain text secret                                          │
│         │                                                   │
│         ▼                                                   │
│    SOPS encrypts ──────> Ledger GPG signs                   │
│         │                     │                             │
│         │                     ▼                             │
│         │              [Confirm on device]                  │
│         │                     │                             │
│         ▼                     ▼                             │
│    Encrypted file (safe for Git)                            │
│                                                             │
└─────────────────────────────────────────────────────────────┘
```

## Setup (Already Configured)

Your Nix configuration includes:

### 1. Flake Inputs

```nix
inputs = {
  sops-nix = {
    url = "github:Mic92/sops-nix";
    inputs.nixpkgs.follows = "nixpkgs";
  };
};
```

### 2. Darwin Module

```nix
darwinConfigurations."wikigen-mac" = darwin.lib.darwinSystem {
  modules = [
    sops-nix.darwinModules.sops
    # ...
  ];
};
```

### 3. SOPS Configuration (nix/modules/secrets/sops.nix)

```nix
sops = {
  gnupg.home = "~/.gnupg-ledger";
  defaultSopsFile = ./nix/secrets/secrets.yaml;
};

environment.variables = {
  GNUPGHOME = "/Users/wikigen/.gnupg-ledger";
};
```

### 4. SOPS Rules (.sops.yaml)

```yaml
creation_rules:
  - path_regex: .*\.(yaml|json|env|ini)$
    pgp: >-
      D2A7EC63E350CC488197CB2ED369B07E00FB233E
```

## Directory Structure

```
Config/
├── .sops.yaml                          # SOPS configuration
├── nix/
│   └── secrets/
│       ├── README.md                   # Usage documentation
│       ├── secrets.yaml.example        # Template
│       ├── secrets.yaml                # Encrypted secrets (safe to commit)
│       └── test-secret.yaml            # Test file
└── docs/
    └── sops.md                         # This guide
```

## Usage

### Environment Setup

Before using SOPS, ensure your environment is configured:

```bash
# Set GPG home directory to Ledger keyring
export GNUPGHOME=/Users/wikigen/.gnupg-ledger

# Verify ledger-gpg-agent is running
pgrep -f ledger-gpg-agent

# If not running, start it:
ledger-gpg-agent --homedir ~/.gnupg-ledger --server --verbose &
```

**Pro tip**: Add to your `~/.zshrc`:
```bash
export GNUPGHOME=/Users/wikigen/.gnupg-ledger
```

### Creating a New Secret File

#### Method 1: From Example Template

```bash
# Copy the example
cp nix/secrets/secrets.yaml.example nix/secrets/my-secrets.yaml

# Edit and encrypt in one step
sops nix/secrets/my-secrets.yaml
```

#### Method 2: Create from Scratch

```bash
# SOPS will create an empty file, open editor, then encrypt
sops nix/secrets/my-secrets.yaml
```

**What happens:**
1. SOPS contacts your Ledger via `ledger-gpg-agent`
2. Ledger displays "Sign message"
3. Press button to confirm
4. Editor opens with decrypted content
5. Make your changes and save
6. SOPS re-encrypts on save

### Editing Encrypted Secrets

```bash
sops nix/secrets/secrets.yaml
```

SOPS will:
1. Decrypt the file (requires Ledger confirmation)
2. Open in your `$EDITOR` (defaults to `vim`)
3. Re-encrypt when you save and exit

### Viewing Secrets

```bash
# Decrypt and print to stdout
sops -d nix/secrets/secrets.yaml

# View specific key
sops -d --extract '["example"]["api_key"]' nix/secrets/secrets.yaml
```

### Different File Formats

```bash
# JSON
sops secrets.json

# Environment file
sops .env

# INI file
sops config.ini

# Binary file
sops --input-type binary --output-type binary secret.bin
```

### Encrypting an Existing File

```bash
# In-place encryption
sops --encrypt --in-place secrets.yaml

# Create encrypted copy
sops --encrypt secrets.yaml > secrets.enc.yaml
```

## Using Secrets in Nix

### Basic Secret Declaration

In your host configuration (e.g., `hosts/wikigen-mac.nix`):

```nix
{
  # Declare a secret
  sops.secrets."example/api_key" = {};

  # The secret will be available at:
  # /run/secrets/example/api_key
}
```

### Custom Secret Path

```nix
sops.secrets."example/api_key" = {
  path = "/run/secrets/my_api_key";
};
```

### Secret with Specific Owner/Mode

```nix
sops.secrets."database/password" = {
  owner = "wikigen";
  mode = "0400";  # Read-only for owner
};
```

### Using Secrets in Services

```nix
{
  # Declare the secret
  sops.secrets."app/jwt_secret" = {};

  # Reference in a launchd service
  launchd.user.agents.myapp = {
    config = {
      ProgramArguments = [
        "${pkgs.myapp}/bin/myapp"
        "--jwt-secret-file"
        config.sops.secrets."app/jwt_secret".path
      ];
    };
  };
}
```

### Using Secrets in Home Manager

In your user config (e.g., `home/users/wikigen.nix`):

```nix
{ config, ... }:
{
  # Create a config file with secret
  home.file.".config/myapp/config.json".text = builtins.toJSON {
    api_key_file = config.sops.secrets."example/api_key".path;
  };
}
```

### Environment Variables from Secrets

```nix
{
  sops.secrets."aws/credentials" = {};

  # Read secret content into environment
  environment.variables = {
    AWS_CREDENTIALS_FILE = config.sops.secrets."aws/credentials".path;
  };
}
```

## Secret File Format

SOPS supports nested YAML structures:

```yaml
# Development secrets
dev:
  database:
    host: localhost
    port: 5432
    password: dev_password_here
  api_key: dev_api_key_here

# Production secrets
prod:
  database:
    host: prod-db.example.com
    port: 5432
    password: prod_password_here
  api_key: prod_api_key_here

# AWS credentials
aws:
  access_key_id: AKIAIOSFODNN7EXAMPLE
  secret_access_key: wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY

# Application secrets
app:
  jwt_secret: super-secret-jwt-signing-key-32-bytes
  encryption_key: another-32-byte-encryption-key
```

**After encryption**, this becomes:

```yaml
dev:
    database:
        host: ENC[AES256_GCM,data:bG9jYWxob3N0,iv:...]
        port: ENC[AES256_GCM,data:NTQzMg==,iv:...]
        password: ENC[AES256_GCM,data:ZGV2X3Bhc3N3b3JkX2hlcmU=,iv:...]
    api_key: ENC[AES256_GCM,data:ZGV2X2FwaV9rZXlfaGVyZQ==,iv:...]
sops:
    pgp:
        - fp: D2A7EC63E350CC488197CB2ED369B07E00FB233E
    # ... metadata ...
```

Notice:
- **Structure is visible**: You can see keys and organization
- **Values are encrypted**: Actual secrets are protected
- **Git-diffable**: Changes show which values changed, not content

## Advanced Usage

### Multiple GPG Keys

To allow multiple people to decrypt secrets:

```yaml
# .sops.yaml
creation_rules:
  - path_regex: .*\.yaml$
    pgp: >-
      D2A7EC63E350CC488197CB2ED369B07E00FB233E,
      ANOTHERKEY1234567890ABCDEF1234567890ABCDEF
```

### Rotating Keys

If you need to change encryption keys:

```bash
# Update .sops.yaml with new key(s)
# Then rotate all secrets
sops updatekeys nix/secrets/secrets.yaml
```

This re-encrypts the file with the new key configuration.

### Different Keys for Different Files

```yaml
# .sops.yaml
creation_rules:
  # Development secrets
  - path_regex: secrets/dev/.*\.yaml$
    pgp: >-
      D2A7EC63E350CC488197CB2ED369B07E00FB233E

  # Production secrets (different key)
  - path_regex: secrets/prod/.*\.yaml$
    pgp: >-
      PRODUCTIONKEY1234567890ABCDEF1234567890AB
```

### Extracting Specific Keys

```bash
# Get a single value
sops -d --extract '["database"]["password"]' secrets.yaml

# Use in scripts
DB_PASSWORD=$(sops -d --extract '["database"]["password"]' secrets.yaml)
```

### Encrypting Specific Keys Only

```yaml
# .sops.yaml
creation_rules:
  - path_regex: config\.yaml$
    encrypted_regex: '^(password|api_key|secret)$'
```

Only keys matching the regex will be encrypted.

## Integration with Git

### What to Commit

✅ **DO commit:**
- `.sops.yaml` (configuration)
- Encrypted secret files (`secrets.yaml`)
- `nix/secrets/README.md`
- `nix/secrets/secrets.yaml.example`

❌ **DON'T commit:**
- Unencrypted secrets
- GPG private keys
- `secrets.yaml.example` with real secrets

### Git Configuration

Add to `.gitignore` if you have temporary unencrypted files:

```gitignore
# Temporary unencrypted secrets
*.dec.yaml
*.dec.json
*_decrypted.*
```

### Pre-commit Hook

To ensure secrets are always encrypted:

```yaml
# .pre-commit-config.yaml
repos:
  - repo: https://github.com/getsops/sops
    rev: v3.8.1
    hooks:
      - id: sops-check
```

## Troubleshooting

### "No GPG key found"

**Problem**: SOPS can't find your Ledger GPG key.

**Solution**:
```bash
# Ensure GNUPGHOME points to Ledger keyring
export GNUPGHOME=/Users/wikigen/.gnupg-ledger

# Verify key is visible
gpg --list-keys

# Should show: D2A7EC63E350CC488197CB2ED369B07E00FB233E
```

### "Failed to get data key"

**Problem**: SOPS can't decrypt with your key.

**Solution**:
```bash
# Check .sops.yaml has correct key fingerprint
cat .sops.yaml

# Verify fingerprint matches your key
gpg --list-keys --fingerprint

# Ensure ledger-gpg-agent is running
pgrep -f ledger-gpg-agent || \
  ledger-gpg-agent --homedir ~/.gnupg-ledger --server --verbose &
```

### "End of file" Error

**Problem**: Agent can't communicate with Ledger.

**Solution**:
1. Check Ledger is connected and unlocked
2. Open "SSH/GPG Agent" app on Ledger
3. Screen should show "SSH/GPG Agent is ready"
4. Restart agent:
   ```bash
   killall ledger-gpg-agent
   ledger-gpg-agent --homedir ~/.gnupg-ledger --server --verbose &
   sleep 2
   ```

### "Could not decrypt"

**Problem**: File encrypted with different key.

**Solution**:
```bash
# Check which keys can decrypt the file
sops -d --verbose secrets.yaml

# Re-encrypt with your current key
sops updatekeys secrets.yaml
```

### Ledger Not Responding

**Checklist**:
- [ ] Ledger connected via USB
- [ ] Ledger unlocked (PIN entered)
- [ ] SSH/GPG Agent app is open on device
- [ ] Screen shows "SSH/GPG Agent is ready"
- [ ] `ledger-gpg-agent` process is running

**Test**:
```bash
# Try a simple GPG operation
echo "test" | gpg --clearsign
# Should prompt Ledger for confirmation
```

### SOPS Opens Wrong Editor

**Problem**: SOPS opens `vim` but you want a different editor.

**Solution**:
```bash
# Set editor in shell config (~/.zshrc)
export EDITOR="nano"  # or "code --wait", "emacs", etc.

# Or set for single command
EDITOR=nano sops secrets.yaml
```

## Remote Deployment Strategies

When deploying to remote servers (EC2, VPS, etc.), your Ledger hardware wallet is physically connected to your laptop, creating a challenge: **How do you decrypt SOPS secrets during remote system builds?**

This section covers four strategies for managing SOPS secrets on remote machines when your Ledger GPG key is only available locally.

### Strategy Comparison

| Strategy | Security | Automation | Complexity | Best For |
|----------|----------|------------|------------|----------|
| **Age Keys** | Good | Excellent | Low | Production servers, CI/CD |
| **Local Build + Deploy** | Excellent | Good | Medium | Security-critical deployments |
| **GPG Agent Forwarding** | Excellent | Poor | Medium | One-off debugging, manual deployments |
| **Separate GPG Key** | Good | Excellent | Low | Fully automated CI/CD pipelines |

---

### Option 1: Age Keys (Recommended)

**Concept**: Encrypt secrets with both your Ledger GPG key AND an age key that lives on the remote machine. Your laptop uses the Ledger, the remote server uses its age key.

#### Setup

**1. Generate age key on remote server (or locally for deployment)**

```bash
# On EC2 instance or locally
age-keygen -o /etc/sops/age-keys.txt

# Output will show:
# Public key: age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p
```

**2. Update `.sops.yaml` to use both keys**

```yaml
# .sops.yaml
keys:
  - &ledger_gpg D2A7EC63E350CC488197CB2ED369B07E00FB233E
  - &ec2_age age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p

creation_rules:
  # All secrets can be decrypted by either key
  - path_regex: nix/secrets/.*\.(yaml|json)$
    key_groups:
      - pgp:
          - *ledger_gpg
        age:
          - *ec2_age
```

**3. Re-encrypt existing secrets (on laptop with Ledger)**

```bash
export GNUPGHOME=~/.gnupg-ledger
sops updatekeys nix/secrets/secrets.yaml
# Ledger will prompt for confirmation
```

**4. Configure remote NixOS to use age key**

```nix
# hosts/ec2-instance.nix or nix/modules/cloud/ec2-base.nix
{
  sops = {
    # Point to age key file
    age.keyFile = "/etc/sops/age-keys.txt";

    # Disable GPG (not available on remote)
    gnupg.sshKeyPaths = [];
  };

  # Ensure key file is present
  environment.etc."sops/age-keys.txt" = {
    text = "AGE-SECRET-KEY-1..."; # Or manage via another secret mechanism
    mode = "0400";
  };
}
```

**5. Deploy age key to remote server**

```bash
# Copy age key to remote (one-time setup)
scp /etc/sops/age-keys.txt admin@your-server.com:/tmp/
ssh admin@your-server.com "sudo mkdir -p /etc/sops && sudo mv /tmp/age-keys.txt /etc/sops/ && sudo chmod 400 /etc/sops/age-keys.txt"
```

#### Pros & Cons

✅ **Pros:**
- Simple workflow: encrypt on laptop with Ledger, decrypt on server with age
- Age is designed for this use case (vs GPG's complexity)
- Fully automated remote deployments
- Can rotate age keys independently

❌ **Cons:**
- Age private key stored on remote disk (encrypted at rest by EBS/LVM but readable if server compromised)
- Requires initial secure transfer of age key to server
- Two keys to manage (Ledger + age)

#### When to Use

- **Production servers** where automated deployments are critical
- **CI/CD pipelines** that need to decrypt secrets without human intervention
- **Multiple environments** (dev/staging/prod) with different age keys per environment

---

### Option 2: Local Build + Deploy Closure (Most Secure)

**Concept**: Build the complete NixOS system on your laptop (with Ledger access), then copy the pre-built system closure to the remote server. No SOPS decryption happens remotely.

#### Workflow

**1. Build system closure locally (using Linux builder on macOS)**

```bash
# On laptop: Build the full system
nix build .#nixosConfigurations.ec2-matrix.config.system.build.toplevel \
  --system x86_64-linux

# SOPS secrets are decrypted during build using Ledger
# Ledger prompts for confirmation
# Result contains decrypted secrets baked into /nix/store paths
```

**2. Copy closure to remote server**

```bash
# Copy entire closure to remote
nix copy --to ssh://admin@your-server.com ./result

# Alternative: Use nix-copy-closure
nix-copy-closure --to admin@your-server.com ./result
```

**3. Activate on remote server**

```bash
# SSH to remote
ssh admin@your-server.com

# Set the system profile to the new closure
sudo nix-env -p /nix/var/nix/profiles/system --set /nix/store/...-nixos-system-ec2-matrix-24.05

# Activate the new system
sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch
```

#### Automated Deployment Script

```bash
#!/usr/bin/env bash
# deploy.sh - Build locally and deploy to remote

set -euo pipefail

HOST="${1:-admin@your-server.com}"
FLAKE_REF=".#nixosConfigurations.ec2-matrix"

echo "Building system closure locally..."
nix build "${FLAKE_REF}.config.system.build.toplevel" \
  --system x86_64-linux \
  --out-link ./result-remote

echo "Copying closure to ${HOST}..."
nix copy --to "ssh://${HOST}" ./result-remote

REMOTE_PATH=$(readlink -f ./result-remote)

echo "Activating on remote..."
ssh "${HOST}" <<EOF
  sudo nix-env -p /nix/var/nix/profiles/system --set "${REMOTE_PATH}"
  sudo "${REMOTE_PATH}/bin/switch-to-configuration" switch
EOF

echo "Deployment complete!"
```

#### Pros & Cons

✅ **Pros:**
- **Most secure**: No private keys on remote server
- Ledger only needed during local build
- Secrets are in Nix store paths (immutable, versioned)
- Rollback support (Nix profiles)

❌ **Cons:**
- Requires working Linux builder on macOS
- Large bandwidth usage (entire closure, not just diff)
- Build happens on laptop (slower than native remote build)
- Need to handle initial system bootstrapping separately

#### When to Use

- **High-security environments** where no private keys can exist on servers
- **Immutable infrastructure** where servers are rebuilt frequently
- **Audited deployments** where you need local approval (Ledger confirmation) before deploy
- **Air-gapped environments** (with sneakernet transfer)

---

### Option 3: GPG Agent Forwarding (Manual Deployments)

**Concept**: Forward your local GPG agent (connected to Ledger) to the remote server over SSH. The remote server uses your local Ledger for decryption.

#### Setup

**1. Configure SSH forwarding on laptop**

```bash
# ~/.ssh/config
Host ec2-matrix
  HostName your-server.com
  User admin

  # Forward GPG agent sockets
  RemoteForward /run/user/1000/gnupg/S.gpg-agent $(gpgconf --list-dirs agent-socket)
  RemoteForward /run/user/1000/gnupg/S.gpg-agent.extra $(gpgconf --list-dirs agent-extra-socket)

  # Allow socket rebinding (required for agent forwarding)
  StreamLocalBindUnlink yes
```

**2. Ensure ledger-gpg-agent is running locally**

```bash
# On laptop
export GNUPGHOME=~/.gnupg-ledger
pgrep -f ledger-gpg-agent || \
  ledger-gpg-agent --homedir ~/.gnupg-ledger --server --verbose &
```

**3. SSH to remote with agent forwarding**

```bash
ssh ec2-matrix
```

**4. Configure remote session to use forwarded agent**

```bash
# On remote server (after SSH)
export GNUPGHOME=/run/user/1000/gnupg

# Test GPG access
gpg --card-status
# Should show your Ledger card

# Now SOPS can use your remote agent
sops -d /path/to/secrets.yaml
# Ledger on your laptop will prompt for confirmation
```

**5. Remote NixOS build will use forwarded agent**

```bash
# On remote, rebuild with Ledger access
sudo -E nixos-rebuild switch --flake .#ec2-matrix
# Each secret decryption prompts Ledger on your laptop
```

#### Pros & Cons

✅ **Pros:**
- **Zero keys on remote**: All operations use local Ledger
- No additional key management
- Transparent to SOPS (just works)

❌ **Cons:**
- **Manual only**: Requires active SSH connection
- Must respond to Ledger prompts during remote build
- Not suitable for automation/CI
- Connection loss = build failure
- Latency for each GPG operation

#### When to Use

- **One-off debugging** of secret issues on remote servers
- **Manual security audits** where you want per-operation confirmation
- **Emergency fixes** when age keys are not set up
- **Development/testing** of new secret configurations

---

### Option 4: Dedicated Remote GPG Key

**Concept**: Generate a separate GPG key directly on the remote server, add it to `.sops.yaml` alongside your Ledger key. The remote server uses its own key for automation.

#### Setup

**1. Generate GPG key on remote server**

```bash
# On remote server
gpg --batch --gen-key <<EOF
%no-protection
Key-Type: RSA
Key-Length: 4096
Name-Real: EC2 Matrix Server
Name-Email: matrix@example.com
Expire-Date: 1y
EOF

# Export public key
gpg --armor --export matrix@example.com > ec2-matrix-pubkey.asc

# Get fingerprint
gpg --fingerprint matrix@example.com
# Example: 1234 5678 90AB CDEF 1234 5678 90AB CDEF 1234 5678
```

**2. Copy public key to laptop and import**

```bash
# On laptop
scp admin@your-server.com:~/ec2-matrix-pubkey.asc .
gpg --import ec2-matrix-pubkey.asc
```

**3. Update `.sops.yaml` with both keys**

```yaml
# .sops.yaml
keys:
  - &ledger_gpg D2A7EC63E350CC488197CB2ED369B07E00FB233E
  - &ec2_gpg 1234567890ABCDEF1234567890ABCDEF12345678

creation_rules:
  - path_regex: nix/secrets/.*\.yaml$
    pgp: >-
      D2A7EC63E350CC488197CB2ED369B07E00FB233E,
      1234567890ABCDEF1234567890ABCDEF12345678
```

**4. Re-encrypt secrets with both keys (on laptop)**

```bash
export GNUPGHOME=~/.gnupg-ledger
sops updatekeys nix/secrets/secrets.yaml
# Secrets now decryptable by either key
```

**5. Remote builds work automatically**

```bash
# On remote
sudo nixos-rebuild switch --flake .#ec2-matrix
# Uses local GPG key, no Ledger needed
```

#### Key Rotation Strategy

```bash
# Set expiration on remote key
gpg --quick-set-expire <fingerprint> 1y

# Or rotate annually
gpg --delete-secret-keys matrix@example.com
gpg --batch --gen-key <config>
# Update .sops.yaml and sops updatekeys
```

#### Pros & Cons

✅ **Pros:**
- Fully automated remote builds
- Simple to understand (just another GPG key)
- Works with existing SOPS workflows
- Can set expiration for regular rotation

❌ **Cons:**
- **Private key on remote disk** (weakest security of all options)
- Key management overhead (rotation, backups)
- If remote compromised, key is exposed
- No hardware security for remote operations

#### When to Use

- **CI/CD pipelines** where no human can approve (GitHub Actions, GitLab CI)
- **Automated infrastructure** (Terraform, NixOps)
- **Low-security secrets** (non-sensitive configs, API keys for dev services)
- **Rapid prototyping** where security is less critical

---

### Hybrid Approach: Multiple Keys Per Environment

Combine strategies for different secret sensitivity levels:

```yaml
# .sops.yaml
keys:
  - &ledger_gpg D2A7EC63E350CC488197CB2ED369B07E00FB233E
  - &ec2_age age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p
  - &ci_gpg 1234567890ABCDEF1234567890ABCDEF12345678

creation_rules:
  # High-security secrets: Ledger only + age for remote
  - path_regex: nix/secrets/prod/database\.yaml$
    key_groups:
      - pgp:
          - *ledger_gpg
        age:
          - *ec2_age

  # Medium-security secrets: Ledger + age + CI
  - path_regex: nix/secrets/prod/.*\.yaml$
    key_groups:
      - pgp:
          - *ledger_gpg
          - *ci_gpg
        age:
          - *ec2_age

  # Low-security secrets: All keys
  - path_regex: nix/secrets/dev/.*\.yaml$
    pgp: >-
      D2A7EC63E350CC488197CB2ED369B07E00FB233E,
      1234567890ABCDEF1234567890ABCDEF12345678
    age:
      - *ec2_age
```

**Benefits:**
- High-security secrets require Ledger (local build + deploy)
- Medium-security secrets can be deployed by CI
- Low-security dev secrets fully automated

---

### Decision Matrix

**Choose Age Keys if:**
- You need automated deployments
- Security requirements are moderate to high
- You're comfortable with age key management
- You want the simplest remote setup

**Choose Local Build + Deploy if:**
- Security is paramount (no keys on remote)
- You have a working Linux builder
- Deployment frequency is low to medium
- You want immutable deployments

**Choose GPG Forwarding if:**
- You're doing one-off manual deployments
- You want zero keys on remote
- You can monitor Ledger prompts during build
- This is temporary/debugging

**Choose Dedicated GPG Key if:**
- Fully automated CI/CD is required
- You cannot have any local build step
- Security requirements are lower
- You're willing to manage key rotation

---

### Example: Matrix Server on EC2 with Age Keys

Based on the Matrix deployment in `docs/future/matrix.md`, here's a complete age-based setup:

**1. Generate age key locally (for deployment)**

```bash
age-keygen -o matrix-age-key.txt
# Public key: age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p
```

**2. Update `.sops.yaml`**

```yaml
keys:
  - &ledger D2A7EC63E350CC488197CB2ED369B07E00FB233E
  - &matrix_age age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p

creation_rules:
  - path_regex: nix/secrets/matrix-.*\.yaml$
    key_groups:
      - pgp:
          - *ledger
        age:
          - *matrix_age
  - path_regex: nix/secrets/turn-.*
    key_groups:
      - pgp:
          - *ledger
        age:
          - *matrix_age
```

**3. Create and encrypt Matrix secrets (on laptop with Ledger)**

```bash
export GNUPGHOME=~/.gnupg-ledger

# Create secrets
TURN_SECRET=$(openssl rand -base64 48)
cat > nix/secrets/matrix-registration.yaml <<EOF
registration_shared_secret: "$(openssl rand -base64 48)"
EOF

cat > nix/secrets/matrix-turn.yaml <<EOF
turn_shared_secret: "$TURN_SECRET"
EOF

echo "$TURN_SECRET" > nix/secrets/turn-secret

# Encrypt with both Ledger and age
sops -e -i nix/secrets/matrix-registration.yaml
sops -e -i nix/secrets/matrix-turn.yaml
sops -e -i nix/secrets/turn-secret
```

**4. Update Matrix profile for age**

```nix
# nix/profiles/matrix-server.nix
{ config, lib, pkgs, ... }:
{
  # Use age key on EC2
  sops.age.keyFile = "/etc/sops/age-keys.txt";

  sops.secrets = {
    "matrix-registration" = {
      sopsFile = ../../secrets/matrix-registration.yaml;
      format = "yaml";
      owner = "matrix-synapse";
      mode = "0400";
    };
    "matrix-turn" = {
      sopsFile = ../../secrets/matrix-turn.yaml;
      format = "yaml";
      owner = "matrix-synapse";
      mode = "0400";
    };
    "turn-secret" = {
      sopsFile = ../../secrets/turn-secret;
      format = "binary";
      owner = "turnserver";
      mode = "0400";
    };
  };
}
```

**5. Deploy age key to EC2**

```bash
# Copy age key to remote
scp matrix-age-key.txt admin@matrix.example.com:/tmp/

# Install with correct permissions
ssh admin@matrix.example.com <<'EOF'
  sudo mkdir -p /etc/sops
  sudo mv /tmp/matrix-age-key.txt /etc/sops/age-keys.txt
  sudo chmod 400 /etc/sops/age-keys.txt
  sudo chown root:root /etc/sops/age-keys.txt
EOF

# Securely delete local copy
shred -u matrix-age-key.txt
```

**6. Build and deploy (or build on EC2)**

```bash
# Option A: Build on EC2 directly
ssh admin@matrix.example.com
sudo nixos-rebuild switch --flake .#ec2-matrix

# Option B: Build locally and copy
nix build .#nixosConfigurations.ec2-matrix.config.system.build.toplevel --system x86_64-linux
nix copy --to ssh://admin@matrix.example.com ./result
ssh admin@matrix.example.com "sudo nix-env -p /nix/var/nix/profiles/system --set $(readlink ./result) && sudo $(readlink ./result)/bin/switch-to-configuration switch"
```

Now your Matrix server can decrypt secrets using the age key, while you manage them locally with your Ledger.

---

## Best Practices

### Secret Organization

**Good structure**:
```yaml
# Group by environment and service
dev:
  database:
    password: xxx
  redis:
    password: xxx

prod:
  database:
    password: xxx
  redis:
    password: xxx
```

**Avoid**:
```yaml
# Flat, unclear structure
db_password: xxx
redis_pw: xxx
prod_db_password: xxx
```

### Secret Naming

- Use descriptive names: `database_password` not `dbpw`
- Include context: `prod/api_key` not just `key`
- Be consistent: `api_key` everywhere, not mixing with `apiKey`

### File Organization

```
nix/secrets/
├── common.yaml          # Shared across all environments
├── development.yaml     # Dev-only secrets
├── production.yaml      # Prod-only secrets
└── personal.yaml        # Your personal API keys
```

### Secret Rotation

1. Generate new secret value
2. Update in SOPS file: `sops secrets.yaml`
3. Rebuild system: `darwin-rebuild switch --flake .#wikigen-mac`
4. Verify new secret works
5. Revoke old secret in external system

### Backup Strategy

Your secrets are encrypted with your Ledger GPG key. To ensure access:

1. **Ledger backup**: Securely store your 24-word recovery phrase
2. **Alternative access**: Consider adding a second GPG key (different Ledger or software key)
3. **Test recovery**: Periodically verify you can recover keys from seed

## Security Notes

### Threat Model

**What SOPS protects against:**
- ✅ Secrets leaked in Git repository
- ✅ Secrets readable on disk
- ✅ Secrets accidentally committed to public repos

**What SOPS doesn't protect against:**
- ❌ Malware on your computer (can read decrypted secrets in memory)
- ❌ Physical access to running system (secrets in /run/secrets/)
- ❌ Compromise of Ledger device itself

### Hardware Security

- **Private key never leaves Ledger**: Only signs/decrypts on device
- **Physical confirmation required**: Must press button for every operation
- **No remote exploitation**: Can't decrypt without physical device
- **Recovery**: Keys derived from 24-word seed (keep secure!)

### Operational Security

1. **Lock your screen** when away from computer
2. **Remove Ledger** when not actively using SOPS
3. **Audit secret access** via Git history
4. **Rotate secrets** periodically
5. **Use unique secrets** per environment

## Quick Reference

### Common Commands

```bash
# Setup environment
export GNUPGHOME=/Users/wikigen/.gnupg-ledger

# Create/edit secret
sops secrets.yaml

# View secret
sops -d secrets.yaml

# Extract value
sops -d --extract '["key"]["subkey"]' secrets.yaml

# Encrypt existing file
sops --encrypt --in-place file.yaml

# Rotate keys
sops updatekeys secrets.yaml

# Check which keys can decrypt
sops -d --verbose secrets.yaml
```

### File Locations

- **Configuration**: `.sops.yaml`
- **Secrets directory**: `nix/secrets/`
- **GPG keyring**: `~/.gnupg-ledger/`
- **Agent logs**: `~/.local/share/ledger-gpg-agent.log`
- **Decrypted secrets**: `/run/secrets/` (runtime only)

### Key Information

- **Fingerprint**: `D2A7EC63E350CC488197CB2ED369B07E00FB233E`
- **Identity**: Luc Chartier <luc@distorted.media>
- **Algorithm**: ECDSA (NIST P-256)
- **Storage**: Ledger Nano S hardware wallet

## Related Documentation

- [Ledger Setup Guide](../hardware-security/ledger-setup.md) - Hardware wallet configuration
- [Ledger Deep Dive](../hardware-security/ledger-overview.md) - Comprehensive Ledger guide
- [GPG Signing](../hardware-security/gpg-signing.md) - GPG configuration and commit signing
- [Design Doc](../../architecture/design.md) - Overall Nix configuration architecture
- [Structure Guide](../../architecture/structure.md) - Modular configuration explained

## External References

- [SOPS GitHub](https://github.com/getsops/sops) - Official SOPS repository
- [sops-nix](https://github.com/Mic92/sops-nix) - NixOS integration
- [SOPS Guide](https://github.com/getsops/sops#usage) - Official usage guide
- [Mozilla SOPS](https://blog.mozilla.org/security/2015/08/11/managing-secrets-with-sops/) - Original announcement

## Next Steps

Now that SOPS is configured:

1. **Create your first real secret**:
   ```bash
   sops nix/secrets/secrets.yaml
   ```

2. **Use it in your config**:
   ```nix
   sops.secrets."my-app/api-key" = {};
   ```

3. **Rebuild your system**:
   ```bash
   darwin-rebuild switch --flake .#wikigen-mac
   ```

4. **Verify secret is available**:
   ```bash
   ls -l /run/secrets/
   ```

Happy secret managing! 🔐
