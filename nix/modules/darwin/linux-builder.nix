# Linux builder configuration for nix-darwin
# Provides aarch64-linux and x86_64-linux build capabilities on Apple Silicon
{ config, pkgs, lib, ... }:

let
  # Primary user from system config
  userName = config.system.primaryUser or "wikigen";
  userHome = "/Users/${userName}";
  configPath = "${userHome}/Config";

  # Check if linux builder is enabled
  cfg = config.services.linux-builder;

  # Auto-detect if builder secrets exist (for bootstrap scenario)
  # Simply check if the SOPS secrets file exists (it's encrypted, can't read contents)
  secretsExist = builtins.pathExists ../../secrets/secrets.yaml;
in
{
  options.services.linux-builder = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = secretsExist;  # Auto-enable if secrets exist
      description = "Enable Linux builder with SOPS secrets deployment";
    };

    enableX86_64 = lib.mkOption {
      type = lib.types.bool;
      default = false;  # Disabled by default (slow emulation)
      description = "Enable x86_64 Linux builder with QEMU emulation (slower)";
    };
  };

  config = lib.mkIf cfg.enable {
    # Configure the Linux builder VMs with SSL certificates
    nix.linux-builder.config = { pkgs, ... }: {
      # Provide CA bundle inside the VM
      security.pki.certificateFiles = [
        "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
      ];

      # Tell Nix daemon to use it
      nix.settings.ssl-cert-file = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";

      # Environment variables for other tools
      environment.variables = {
        SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        NIX_SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
      };
    };

    # Deploy builder SSH keys from SOPS during activation
    # Note: sops-nix doesn't properly support system-level secrets on darwin,
    # so we use a custom activation script that runs as the user to access GPG
    system.activationScripts.postActivation.text = lib.mkAfter ''
      echo >&2 "Deploying Linux builder SSH keys from SOPS..."

      # Run SOPS as the user to access their GPG keyring and agent
      # The user's Ledger GPG agent must be running for this to work
      # Use SOPS_GPG_EXEC to force SOPS to use GPG binary instead of reading keyring directly
      # Add trailing newline since SOPS YAML literal blocks (|-) strip final newlines
      # Deploy to /etc/nix for nix-daemon (root)
      { sudo -u ${userName} sh -c '
        export GNUPGHOME="${userHome}/.gnupg-ledger"
        export SOPS_GPG_EXEC="${pkgs.gnupg}/bin/gpg"
        ${pkgs.sops}/bin/sops -d --extract "[\"builder/ssh_key_private\"]" ${../../secrets/secrets.yaml}
      '; echo; } | tee /etc/nix/builder_ed25519.tmp > /dev/null
      chmod 600 /etc/nix/builder_ed25519.tmp
      mv /etc/nix/builder_ed25519.tmp /etc/nix/builder_ed25519

      { sudo -u ${userName} sh -c '
        export GNUPGHOME="${userHome}/.gnupg-ledger"
        export SOPS_GPG_EXEC="${pkgs.gnupg}/bin/gpg"
        ${pkgs.sops}/bin/sops -d --extract "[\"builder/ssh_key_public\"]" ${../../secrets/secrets.yaml}
      '; echo; } | tee /etc/nix/builder_ed25519.pub.tmp > /dev/null
      chmod 644 /etc/nix/builder_ed25519.pub.tmp
      mv /etc/nix/builder_ed25519.pub.tmp /etc/nix/builder_ed25519.pub

      # Also deploy to user directory for builder VMs (owned by user)
      mkdir -p ${userHome}/.nix-linux-builder
      chown ${userName} ${userHome}/.nix-linux-builder
      chmod 700 ${userHome}/.nix-linux-builder

      { sudo -u ${userName} sh -c '
        export GNUPGHOME="${userHome}/.gnupg-ledger"
        export SOPS_GPG_EXEC="${pkgs.gnupg}/bin/gpg"
        ${pkgs.sops}/bin/sops -d --extract "[\"builder/ssh_key_private\"]" ${../../secrets/secrets.yaml}
      '; echo; } | tee ${userHome}/.nix-linux-builder/builder_ed25519.tmp > /dev/null
      chown ${userName} ${userHome}/.nix-linux-builder/builder_ed25519.tmp
      chmod 600 ${userHome}/.nix-linux-builder/builder_ed25519.tmp
      mv ${userHome}/.nix-linux-builder/builder_ed25519.tmp ${userHome}/.nix-linux-builder/builder_ed25519

      { sudo -u ${userName} sh -c '
        export GNUPGHOME="${userHome}/.gnupg-ledger"
        export SOPS_GPG_EXEC="${pkgs.gnupg}/bin/gpg"
        ${pkgs.sops}/bin/sops -d --extract "[\"builder/ssh_key_public\"]" ${../../secrets/secrets.yaml}
      '; echo; } | tee ${userHome}/.nix-linux-builder/builder_ed25519.pub.tmp > /dev/null
      chown ${userName} ${userHome}/.nix-linux-builder/builder_ed25519.pub.tmp
      chmod 644 ${userHome}/.nix-linux-builder/builder_ed25519.pub.tmp
      mv ${userHome}/.nix-linux-builder/builder_ed25519.pub.tmp ${userHome}/.nix-linux-builder/builder_ed25519.pub

      echo >&2 "Builder SSH keys deployed successfully"
    '';

    # Configure Nix to use remote builders via nix.custom.conf
    environment.etc."nix/nix.custom.conf".text = lib.mkAfter ''
      # ARM64 Linux builder (native on Apple Silicon)
      builders = ssh-ng://builder@linux-builder-aarch64 aarch64-linux - 4 1 kvm,big-parallel,nixos-test${
        lib.optionalString cfg.enableX86_64 " ; ssh-ng://builder@linux-builder-x86_64 x86_64-linux - 4 1 kvm,big-parallel,nixos-test"
      }
      builders-use-substitutes = true
      trusted-users = root @admin ${userName}
    '';

    # Launchd service to run the aarch64 Linux builder VM
    launchd.user.agents.nix-linux-builder-aarch64 = {
      serviceConfig = {
        ProgramArguments = [
          "/bin/sh"
          "-c"
          ''
            cd ${configPath} && \
            exec ${pkgs.nix}/bin/nix run --impure --option builders "" ${configPath}#linux-builder-aarch64
          ''
        ];
        KeepAlive = true;
        RunAtLoad = true;
        StandardErrorPath = "${userHome}/Library/Logs/nix-linux-builder/stderr-aarch64.log";
        StandardOutPath = "${userHome}/Library/Logs/nix-linux-builder/stdout-aarch64.log";
        ProcessType = "Background";
        ThrottleInterval = 10;
        WorkingDirectory = configPath;
        EnvironmentVariables = {
          PATH = "/nix/var/nix/profiles/default/bin:/usr/bin:/bin:/usr/sbin:/sbin";
        };
      };
    };

    # Launchd service to run the x86_64 Linux builder VM (if enabled)
    launchd.user.agents.nix-linux-builder-x86_64 = lib.mkIf cfg.enableX86_64 {
      serviceConfig = {
        ProgramArguments = [
          "/bin/sh"
          "-c"
          ''
            cd ${configPath} && \
            exec ${pkgs.nix}/bin/nix run --impure ${configPath}#linux-builder-x86_64
          ''
        ];
        KeepAlive = true;
        RunAtLoad = true;
        StandardErrorPath = "${userHome}/Library/Logs/nix-linux-builder/stderr-x86_64.log";
        StandardOutPath = "${userHome}/Library/Logs/nix-linux-builder/stdout-x86_64.log";
        ProcessType = "Background";
        ThrottleInterval = 10;
        WorkingDirectory = configPath;
        EnvironmentVariables = {
          PATH = "/nix/var/nix/profiles/default/bin:/usr/bin:/bin:/usr/sbin:/sbin";
        };
      };
    };

    # Create log directory
    system.activationScripts.preActivation.text = lib.mkBefore ''
      mkdir -p ${userHome}/Library/Logs/nix-linux-builder
      chown ${userName} ${userHome}/Library/Logs/nix-linux-builder
    '';
  };
}
