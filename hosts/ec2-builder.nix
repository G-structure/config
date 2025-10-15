# EC2 Builder Instance Configuration
# Dedicated x86_64 NixOS remote builder with KMS-based SOPS
{ config, pkgs, lib, ... }:

{
  # Import base modules and profiles
  imports = [
    ../nix/modules/cloud/ec2-base.nix
    ../nix/profiles/nix-builder.nix
  ];

  # Allow unfree packages (some build dependencies may require it)
  nixpkgs.config.allowUnfree = true;

  # System identity
  networking.hostName = "nixos-builder";

  # Admin user (for SSH access and maintenance)
  users.users.admin = {
    isNormalUser = true;
    home = "/home/admin";
    description = "Admin user for builder management";
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJbZzPa6gb0c4ahNuAzTuw+JRt6sh9D9+TNZG8CTYi5g nixos-builder@wikigen"
    ];
  };

  # SOPS configuration - KMS only (no age/PGP keys on the instance)
  # The instance uses its IAM role to authenticate to KMS for decryption
  sops = {
    # Disable age/PGP - use KMS via IAM role only
    age.keyFile = lib.mkForce null;
    gnupg.sshKeyPaths = lib.mkForce [];

    # Secrets for builder configuration (optional - can be configured post-deployment)
    # Uncomment and create builder-secrets.yaml after initial deployment
    # defaultSopsFile = ../nix/secrets/builder-secrets.yaml;
    # secrets = {
    #   "builder/ssh_authorized_keys" = {
    #     owner = "builder";
    #     mode = "0600";
    #     path = "/home/builder/.ssh/authorized_keys";
    #   };
    #
    #   "builder/nix_signing_key" = {
    #     owner = "root";
    #     mode = "0600";
    #     path = "/var/lib/nix-serve/cache-private-key.pem";
    #   };
    # };
  };

  # Additional builder-specific packages
  environment.systemPackages = with pkgs; [
    # Add any additional tools needed for specific build workflows
    cachix  # For publishing to Cachix (optional)
  ];

  # Enhanced Nix configuration for builder
  nix.settings = {
    # Builder-specific settings
    experimental-features = [ "nix-command" "flakes" ];

    # Allow this machine to be used as a remote builder
    trusted-users = [ "@wheel" "builder" "admin" ];

    # Increase max jobs for this powerful machine
    max-jobs = lib.mkDefault 8;
  };

  # CloudWatch logging (optional but recommended)
  # This requires amazon-cloudwatch-agent to be properly configured
  # For now, we'll rely on journald and SSM for log access

  # Firewall rules specific to builder
  networking.firewall = {
    allowedTCPPorts = [
      22      # SSH
      5000    # nix-serve (if enabled)
    ];
  };

  # Performance optimizations for large builds
  # Increase systemd limits for nix-daemon
  systemd.services.nix-daemon.serviceConfig = {
    LimitNOFILE = lib.mkDefault 65536;
    LimitNPROC = lib.mkDefault 4096;
  };

  # System state version - update this carefully
  system.stateVersion = "24.05";

  # Boot configuration inherited from ec2-base.nix
  # Additional boot settings can go here if needed
}
