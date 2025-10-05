# SOPS Secrets Management with Ledger

This directory contains encrypted secrets managed by [SOPS](https://github.com/getsops/sops) using your Ledger hardware wallet.

## Overview

- **Encryption**: Secrets are encrypted using your Ledger GPG key
- **Hardware Security**: Decryption requires physical confirmation on your Ledger device
- **Git Safe**: Encrypted secrets can be safely committed to Git
- **Key**: `D2A7EC63E350CC488197CB2ED369B07E00FB233E`

## Quick Start

### 1. Set GNUPGHOME environment variable

Add this to your shell configuration (`~/.zshrc` or `~/.bashrc`):

```bash
export GNUPGHOME=~/.gnupg-ledger
```

Then reload your shell or run `source ~/.zshrc`.

**Why this is needed**: SOPS needs to find your Ledger GPG key in the correct keyring. The `ledger-gpg-agent` launchd service automatically handles agent startup.

### 2. Verify setup

```bash
# Check that GNUPGHOME is set
echo $GNUPGHOME
# Should output: /Users/wikigen/.gnupg-ledger

# List GPG keys
gpg --list-keys
# Should show your Ledger key: D2A7EC63E350CC488197CB2ED369B07E00FB233E
```

## Usage

### Automated Setup (Recommended)

Use the provided scripts for easier management:

#### Initialize SOPS from scratch

```bash
./scripts/init-sops.sh
```

This script will:
- Check Ledger connection and GPG key
- Copy the example secrets file
- Initialize encryption automatically
- Provide next steps

#### Manage secrets programmatically

```bash
# Set a secret value
./scripts/sops-secret.sh set aws.access_key AKIAIOSFODNN7EXAMPLE

# Set secret from file
./scripts/sops-secret.sh set-file builder.ssh_private ./builder_ed25519

# Generate SSH key pair (stores both private and public keys)
./scripts/sops-secret.sh generate-ssh builder.ssh_key ed25519

# Get a secret value (decrypted)
./scripts/sops-secret.sh get aws.access_key

# Delete a secret
./scripts/sops-secret.sh delete old.secret
```

**Example - Generate SSH keys for Linux builder:**
```bash
# Generate ed25519 key pair and store in SOPS
./scripts/sops-secret.sh generate-ssh builder.ssh_key ed25519

# Keys will be stored as:
# - builder.ssh_key_private (private key)
# - builder.ssh_key_public (public key)
```

**Requirements**: `yq` (YAML processor) - already included in the system packages.

### Manual Usage

#### Creating a New Secret File

```bash
# Copy the example
cp nix/secrets/secrets.yaml.example nix/secrets/secrets.yaml

# First time: Initialize encryption (creates SOPS metadata)
sops -e -i nix/secrets/secrets.yaml
# Confirm on Ledger when prompted (~10 seconds)

# Now you can edit it normally
sops nix/secrets/secrets.yaml
```

**⚠️ CRITICAL**:
- **First encryption** requires `-e -i` flags to initialize SOPS metadata
- **After that**, just use `sops file.yaml` to edit
- You have ~10 seconds to confirm on Ledger or it times out with "End of file" error

#### Editing Encrypted Secrets

```bash
# SOPS will decrypt, open editor, then re-encrypt on save
sops nix/secrets/secrets.yaml
```

**Remember**: Confirm on your Ledger within 10 seconds when prompted.

#### Viewing Encrypted Secrets

```bash
# Decrypt and print to stdout
sops -d nix/secrets/secrets.yaml
```

**Remember**: Confirm on your Ledger when prompted.

### Rotating Keys

If you need to change the encryption key:

```bash
# Update .sops.yaml with new key fingerprint
# Then rotate all secrets
sops updatekeys nix/secrets/secrets.yaml
```

## Using Secrets in Nix

### In darwin-configuration.nix

```nix
{
  # Declare a secret
  sops.secrets."example/api_key" = {
    # Optional: custom path
    # path = "/run/secrets/api_key";
  };

  # Use in a service or environment
  environment.variables = {
    API_KEY = config.sops.secrets."example/api_key".path;
  };
}
```

The secret will be decrypted at activation time and placed in `/run/secrets/`.

### In home-manager

```nix
{
  # Reference a secret in home configuration
  home.file.".config/app/config".text = ''
    api_key = ${config.sops.secrets."example/api_key".path}
  '';
}
```

## Troubleshooting

### "End of file" or "Broken pipe" errors

**Cause**: You didn't confirm on the Ledger within ~10 seconds.

**Solution**: Run the command again and confirm quickly on your Ledger when prompted.

### "Failed to get the data key" or "could not decrypt"

**Cause**: GNUPGHOME is not set or pointing to the wrong keyring.

**Solution**:
```bash
# Check GNUPGHOME
echo $GNUPGHOME
# Should be: /Users/wikigen/.gnupg-ledger

# If not set, add to ~/.zshrc:
export GNUPGHOME=~/.gnupg-ledger

# Reload shell
source ~/.zshrc
```

### Ledger not responding

**Symptoms**: No prompt appears on Ledger, or device seems frozen.

**Solution**:
1. Ensure Ledger is connected via USB and unlocked
2. Open the "SSH/GPG Agent" app on the Ledger device
3. Screen should show "SSH/GPG Agent is ready"
4. Check launchd service status: `launchctl list | grep ledger`
5. Try the operation again

### Key fingerprint mismatch

**Cause**: The key in `.sops.yaml` doesn't match your Ledger key.

**Solution**:
```bash
# Verify the key fingerprint in .sops.yaml matches your key
cat .sops.yaml
# Should show: D2A7EC63E350CC488197CB2ED369B07E00FB233E

# List your keys
gpg --list-keys
# Should show the same fingerprint

# The fingerprints must match exactly
```

## Security Notes

- **Never commit unencrypted secrets**: Only commit `.yaml` files that SOPS has encrypted
- **Hardware confirmation**: Every encryption/decryption requires Ledger button press
- **Key backup**: Your key can be recovered using your Ledger's 24-word recovery phrase
- **Git safety**: The `.sops.yaml` configuration ensures secrets are always encrypted

## Files

- `secrets.yaml.example` - Template with example structure (not encrypted)
- `secrets.yaml` - Your actual secrets (encrypted, safe to commit)
- `.sops.yaml` (in repo root) - SOPS configuration specifying encryption keys

## References

- [SOPS Documentation](https://github.com/getsops/sops)
- [sops-nix Documentation](https://github.com/Mic92/sops-nix)
- [Your Ledger Setup Guide](../../docs/ledger_setup_guide.md)
