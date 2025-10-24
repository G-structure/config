# SOPS secrets management configuration
# Uses Ledger GPG key for encryption/decryption
{ config, pkgs, lib, ... }:
let
  primaryUser = config.system.primaryUser;
  userHome = config.users.users.${primaryUser}.home;
in
{
  # Option to enable/disable SOPS secrets
  options.sops.enableSecrets = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Whether to enable SOPS secrets decryption (requires Ledger)";
  };

  config = lib.mkMerge [
    # SOPS configuration (only when enabled)
    (lib.mkIf config.sops.enableSecrets {
      sops = {
        # Set GNUPGHOME so SOPS can find the Ledger GPG key
        gnupg.home = "${userHome}/.gnupg-ledger";

        # Explicitly disable SSH key paths (we use GPG only)
        gnupg.sshKeyPaths = [];
        age.sshKeyPaths = [];

        # Explicitly disable age key file (we use GPG only)
        age.keyFile = lib.mkForce null;

        # Default secrets file (can be overridden per secret)
        defaultSopsFile = ../../secrets/secrets.yaml;
      };
    })

    # Always provide these packages
    {

      # Environment variables for SOPS/GPG
      environment.variables = {
        # Point SOPS to the Ledger GPG keyring
        GNUPGHOME = lib.mkIf (builtins.hasAttr "users" config && builtins.hasAttr "users" config.users)
          (if builtins.hasAttr config.system.primaryUser config.users.users
           then "${config.users.users.${config.system.primaryUser}.home}/.gnupg-ledger"
           else "~/.gnupg-ledger");
      };

      # System packages for secrets management
      environment.systemPackages = with pkgs; [
        gnupg         # GPG for OpenPGP card (Ledger)
        age           # Modern encryption tool
        ssh-to-age    # Convert SSH keys to age format
        sops          # Secret management
        yq-go         # YAML processor (Go version) for sops-secret.sh script
      ] ++ lib.optionals pkgs.stdenv.isDarwin [
        pinentry_mac  # macOS GUI for GPG PIN entry
      ];
    }
  ];
}
