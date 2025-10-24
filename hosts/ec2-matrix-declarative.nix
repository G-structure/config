# Fully Declarative EC2 Matrix Homeserver Configuration
# Zero-SSH deployment with all configuration managed through Nix
{ config, pkgs, lib, ... }:

let
  # These values can be injected via Terraform/cloud-init user data
  # or set via environment variables during build
  matrixDomain = lib.mkDefault (
    if builtins.getEnv "MATRIX_DOMAIN" != ""
    then builtins.getEnv "MATRIX_DOMAIN"
    else "example.com"
  );
in
{
  imports = [
    ../nix/profiles/matrix-server-declarative.nix
    ../nix/modules/secrets/sops.nix  # SOPS secrets support
  ];

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # System identity
  networking.hostName = "matrix-homeserver";

  # Matrix configuration
  services.matrix = {
    domain = matrixDomain;

    # Initial users to create automatically
    # In production, passwords should come from SOPS
    initialUsers = [
      {
        name = "admin";
        password = config.sops.placeholder."matrix/admin_password";
        displayname = "Administrator";
        admin = true;
      }
      {
        name = "bot";
        password = config.sops.placeholder."matrix/bot_password";
        displayname = "Service Bot";
        admin = false;
      }
    ];

    # Initial rooms to create
    initialRooms = [
      {
        name = "General";
        topic = "General discussion for ${matrixDomain}";
        preset = "public_chat";
        inviteUsers = [];
      }
      {
        name = "Admin";
        topic = "Admin-only discussion";
        preset = "private_chat";
        inviteUsers = ["admin"];
      }
    ];

    # Enable monitoring
    enableMonitoring = true;
  };

  # SOPS secrets configuration
  sops = {
    defaultSopsFile = ../nix/secrets/matrix-secrets.yaml;

    # Use AWS KMS via IAM role (no key file needed)
    age.keyFile = lib.mkForce null;
    gnupg.sshKeyPaths = lib.mkForce [];

    secrets = {
      # Admin credentials
      "matrix/admin_password" = {
        owner = "matrix-synapse";
        group = "matrix-synapse";
        mode = "0400";
      };

      "matrix/bot_password" = {
        owner = "matrix-synapse";
        group = "matrix-synapse";
        mode = "0400";
      };

      # CRITICAL SECURITY KEYS
      "matrix/macaroon_secret_key" = {
        owner = "matrix-synapse";
        group = "matrix-synapse";
        mode = "0400";
      };

      "matrix/form_secret" = {
        owner = "matrix-synapse";
        group = "matrix-synapse";
        mode = "0400";
      };

      # Registration shared secret (will be written to file)
      "matrix/registration_secret" = {
        owner = "matrix-synapse";
        group = "matrix-synapse";
        mode = "0400";
      };

      # Additional config that can override settings
      "matrix/config.yaml" = {
        owner = "matrix-synapse";
        group = "matrix-synapse";
        mode = "0400";
      };

      # TURN server secret
      "turn/secret" = {
        owner = "turnserver";
        group = "turnserver";
        mode = "0400";
      };

      # Backup encryption key
      "backup/encryption_key" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
    };
  };

  # Cloud-init integration for AWS
  # This allows Terraform to pass configuration via user-data
  systemd.services.cloud-init-matrix = {
    description = "Process cloud-init data for Matrix configuration";
    after = [ "network-online.target" ];
    before = [ "matrix-synapse.service" ];
    wantedBy = [ "multi-user.target" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;

      ExecStart = pkgs.writeShellScript "cloud-init-matrix" ''
        #!/usr/bin/env bash
        set -e

        USER_DATA_FILE="/var/lib/cloud/instance/user-data.txt"
        CONFIG_FILE="/etc/matrix-config/cloud-init.json"

        if [ -f "$USER_DATA_FILE" ]; then
          echo "Processing cloud-init user data..."

          # Parse JSON configuration if provided
          if ${pkgs.jq}/bin/jq -e . "$USER_DATA_FILE" >/dev/null 2>&1; then
            mkdir -p /etc/matrix-config
            cp "$USER_DATA_FILE" "$CONFIG_FILE"

            # Extract domain if provided
            DOMAIN=$(${pkgs.jq}/bin/jq -r '.domain // empty' "$CONFIG_FILE")
            if [ -n "$DOMAIN" ]; then
              echo "MATRIX_DOMAIN=$DOMAIN" > /etc/matrix-config/domain
            fi

            # Extract initial users if provided
            ${pkgs.jq}/bin/jq -r '.users[]? // empty' "$CONFIG_FILE" > /etc/matrix-config/users.json || true

            # Extract secrets if provided (should be encrypted)
            ${pkgs.jq}/bin/jq -r '.secrets // empty' "$CONFIG_FILE" > /etc/matrix-config/secrets.json || true
          fi
        fi

        echo "Cloud-init processing complete"
      '';
    };
  };

  # Admin user for emergency SSH access (optional)
  # In fully declarative mode, this can be disabled
  users.users.admin = {
    isNormalUser = true;
    home = "/home/admin";
    description = "Emergency admin user";
    extraGroups = [ "wheel" ];

    # SSH key from SOPS or disabled entirely
    openssh.authorizedKeys.keys = lib.optionals
      (config.sops.secrets ? "admin/ssh_key")
      [ config.sops.placeholder."admin/ssh_key" ];
  };

  # Disable SSH if truly zero-touch is desired
  # services.openssh.enable = lib.mkDefault false;

  # Or restrict SSH to emergency access only
  services.openssh = {
    enable = lib.mkDefault true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      # Only allow admin user
      AllowUsers = [ "admin" ];
    };

    # Automatically disable SSH after initial setup period
    # (e.g., 24 hours after first boot)
    extraConfig = ''
      Match User admin
        AllowTcpForwarding no
        X11Forwarding no
    '';
  };

  # Automated security updates
  system.autoUpgrade = {
    enable = true;
    allowReboot = true;
    dates = "03:00";
  };

  # CloudWatch log shipping (AWS specific)
  systemd.services.cloudwatch-logs = {
    description = "Ship logs to CloudWatch";
    after = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];

    serviceConfig = {
      Type = "simple";
      Restart = "always";

      ExecStart = pkgs.writeShellScript "ship-logs" ''
        #!/usr/bin/env bash
        # This would use CloudWatch agent or custom log shipper
        # Simplified example:
        journalctl -f -u matrix-synapse | while read line; do
          # Send to CloudWatch (requires aws-cli and proper IAM role)
          echo "$line" # In production, use aws logs put-log-events
        done
      '';
    };
  };

  # System packages for maintenance
  environment.systemPackages = with pkgs; [
    # AWS tools
    awscli2
    amazon-cloudwatch-agent

    # Monitoring and debugging
    htop
    iotop
    netstat
    dig
    traceroute

    # Matrix tools
    matrix-synapse
    postgresql

    # Automation tools
    jq
    curl
    expect
  ];

  # Performance tuning and systemd dependencies
  systemd.services.matrix-synapse = {
    # Ensure proper service ordering
    after = [ "postgresql.service" "network-online.target" ];
    requires = [ "postgresql.service" ];

    serviceConfig = {
      LimitNOFILE = lib.mkDefault 65536;
      LimitNPROC = lib.mkDefault 4096;

      # Restart on failure
      Restart = "on-failure";
      RestartSec = "10s";

      # Add startup delay to ensure PostgreSQL is fully ready
      ExecStartPre = "${pkgs.coreutils}/bin/sleep 5";
    };
  };

  # PostgreSQL settings are now in the profile (matrix-server-declarative.nix)
  # with proper locale configuration and performance tuning

  # Automatic garbage collection
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  # System state version
  system.stateVersion = "24.05";
}