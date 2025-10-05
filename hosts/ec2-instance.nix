# EC2 Instance Configuration
{ config, pkgs, lib, ... }:

{
  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # Instance-specific settings
  networking.hostName = "ec2-prod";

  # Add your admin user
  users.users.admin = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      # Add your SSH public keys here
      # "ssh-rsa AAAAB3..."
    ];
  };

  # Production-specific packages
  environment.systemPackages = with pkgs; [
    docker
    docker-compose
    kubectl
    awscli2
    terraform
    git
    vim
    tmux
    htop
    curl
    wget
    jq
  ];

  # Firewall rules for services
  networking.firewall.allowedTCPPorts = [
    80    # HTTP
    443   # HTTPS
  ];

  # Enable Docker for container workloads
  virtualisation.docker = {
    enable = true;
    enableOnBoot = true;
  };

  system.stateVersion = "24.05";
}