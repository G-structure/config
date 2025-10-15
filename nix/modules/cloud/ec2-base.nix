# AWS EC2 base configuration
# Enhanced configuration for EC2 deployments
{ config, pkgs, lib, ... }:
{
  # EC2-specific boot settings
  # Note: nixos-generators "amazon" format handles most boot/filesystem config
  # We only add non-conflicting overrides here
  boot = {
    kernelParams = lib.mkDefault [ "console=ttyS0" ];
    loader.timeout = lib.mkDefault 1;
  };

  # Fix fstab permissions for AWS import (see: https://github.com/NixOS/nixpkgs/issues/71770)
  environment.etc.fstab.mode = "0644";

  # Networking configuration
  networking = {
    hostName = lib.mkDefault "ec2-nixos";
    usePredictableInterfaceNames = false; # Use eth0, eth1, etc.

    # Use systemd-networkd for network management (cloud-friendly)
    useNetworkd = true;
    useDHCP = false; # Disable global DHCP, use per-interface config

    firewall = {
      enable = lib.mkDefault true;
      allowedTCPPorts = lib.mkDefault [ 22 ];
      allowPing = true;
    };
  };

  # Enable systemd-networkd for cloud networking
  systemd.network.enable = true;

  # Configure DHCP on eth0 (primary network interface)
  systemd.network.networks."10-eth0" = {
    matchConfig.Name = "eth0";
    networkConfig.DHCP = "yes";
  };

  # Cloud services
  services = {
    # Cloud-init for EC2 metadata and initial setup
    cloud-init = {
      enable = true;
      network.enable = true;
    };

    # AWS SSM Agent for Session Manager access
    amazon-ssm-agent.enable = lib.mkDefault true;

    # SSH configuration
    openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = lib.mkDefault "prohibit-password";
      };
    };

    # Optional: Tailscale for secure networking
    tailscale.enable = lib.mkDefault false;
  };

  # Essential cloud packages
  environment.systemPackages = with pkgs; [
    awscli2
    htop
    tmux
    vim
    git
    curl
    wget
    jq
  ];

  # Automatic garbage collection
  nix.gc = {
    automatic = true;
    dates = lib.mkDefault "weekly";
    options = lib.mkDefault "--delete-older-than 14d";
  };

  # Minimal environment for cloud
  environment.defaultPackages = lib.mkDefault [ ];
  documentation.enable = lib.mkDefault false;
  documentation.nixos.enable = lib.mkDefault false;

  # Security settings
  security.sudo.wheelNeedsPassword = lib.mkDefault false;

  # Note: For CloudWatch agent support, ensure your IAM instance profile includes:
  # - CloudWatchAgentServerPolicy (for metrics/logs)
  # - AmazonSSMManagedInstanceCore (for SSM agent)
  # These are configured in the Terraform/Terranix infrastructure code.
}
