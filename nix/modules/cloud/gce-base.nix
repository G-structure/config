# GCP GCE base configuration
# Enhanced configuration for GCE deployments
{ config, pkgs, lib, ... }:
{
  # GCE image requirements are handled by nixos-generators format = "gce"
  # No need to import google-compute-image.nix here

  # GCE-specific boot settings
  boot = {
    growPartition = true;
    kernelParams = [ "console=ttyS0" ];
    loader.timeout = lib.mkDefault 10;
  };

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
    autoResize = true;
  };

  # Networking configuration
  networking = {
    hostName = lib.mkDefault "gce-nixos";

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

  # Configure DHCP on the primary network interface
  systemd.network.networks."10-eth0" = {
    matchConfig.Name = "eth0";
    networkConfig.DHCP = "yes";
  };

  # Cloud services
  services = {
    # Google Guest Agent for GCE metadata and accounts
    google-guest-agent.enable = true;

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
    google-cloud-sdk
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
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  # Minimal environment for cloud
  environment.defaultPackages = lib.mkDefault [ ];
  documentation.enable = lib.mkDefault false;
  documentation.nixos.enable = lib.mkDefault false;

  # Security settings
  security.sudo.wheelNeedsPassword = lib.mkDefault false;
}
