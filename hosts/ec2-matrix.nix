# EC2 Matrix Homeserver Configuration
# Production Matrix (Synapse) instance for AWS deployment
{ config, pkgs, lib, ... }:

{
  # Import base modules and Matrix profile
  imports = [
    ../nix/profiles/matrix-server.nix
  ];

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # System identity
  networking.hostName = "matrix-homeserver";

  # Matrix domain configuration
  # This should be set via cloud-init or Terraform user data in production
  # For now, using a placeholder that can be overridden
  services.matrix-synapse.settings.server_name = lib.mkDefault "example.com";

  # Admin user for SSH access and system maintenance
  users.users.admin = {
    isNormalUser = true;
    home = "/home/admin";
    description = "Admin user for Matrix server management";
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      # SSH keys should be provided via Terraform or SOPS
      # "ssh-ed25519 AAAAC3... admin@matrix"
    ];
  };

  # SOPS secrets configuration (optional - can be configured post-deployment)
  # Uncomment and configure after setting up SOPS with KMS
  sops = lib.mkIf (builtins.pathExists ../nix/secrets/matrix-secrets.yaml) {
    defaultSopsFile = ../nix/secrets/matrix-secrets.yaml;
    age.keyFile = lib.mkForce null;  # Use KMS via IAM role
    gnupg.sshKeyPaths = lib.mkForce [];

    secrets = {
      "matrix/registration.yaml" = {
        owner = "matrix-synapse";
        group = "matrix-synapse";
        mode = "0400";
      };
      "matrix/turn.yaml" = {
        owner = "matrix-synapse";
        group = "matrix-synapse";
        mode = "0400";
      };
      "turn/secret" = {
        owner = "turnserver";
        group = "turnserver";
        mode = "0400";
      };
    };
  };

  # Matrix-specific packages for administration
  environment.systemPackages = with pkgs; [
    # Cloud tools
    awscli2

    # System utilities
    vim
    tmux
    htop
    curl
    wget
    jq

    # Matrix administration
    matrix-synapse  # Includes register_new_matrix_user
    postgresql      # For database management
  ];

  # System state version
  system.stateVersion = "24.05";

  # Performance tuning for Matrix
  systemd.services.matrix-synapse.serviceConfig = {
    LimitNOFILE = lib.mkDefault 65536;
    LimitNPROC = lib.mkDefault 4096;
  };

  # Automatic system maintenance
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
}
