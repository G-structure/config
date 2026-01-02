# NixOS Remote Builder Profile
# Optimized configuration for a dedicated Nix build server
{ config, pkgs, lib, ... }:

{
  # Minimal system packages - only what's needed for building and debugging
  environment.systemPackages = with pkgs; [
    # Build essentials
    git
    curl
    wget
    htop
    tmux
    vim

    # Compression tools (often needed for builds)
    gzip
    bzip2
    xz
    zstd

    # Network debugging
    nettools
    inetutils
    iftop

    # AWS CLI for interacting with S3, etc.
    awscli2

    # Process monitoring
    lsof
    psmisc
  ];

  # Nix daemon configuration optimized for building
  nix = {
    settings = {
      # Build settings
      max-jobs = "auto";                    # Use all available cores
      cores = 0;                            # 0 = use all cores per job

      # Optimize for building
      auto-optimise-store = true;           # Automatically deduplicate store
      builders-use-substitutes = true;      # Allow builders to use caches

      # Keep build dependencies for faster rebuilds
      keep-outputs = true;
      keep-derivations = true;

      # Sandbox builds for security and reproducibility
      sandbox = true;

      # Allow unfree packages (some builds require them)
      allowed-users = [ "@wheel" "builder" ];
      trusted-users = [ "@wheel" "builder" ];

      # Performance tuning
      min-free = lib.mkDefault (1024 * 1024 * 1024);        # 1GB minimum free space
      max-free = lib.mkDefault (10 * 1024 * 1024 * 1024);   # 10GB maximum free space

      # Substituters and caches
      substituters = [
        "https://cache.nixos.org"
        "https://nix-community.cachix.org"
      ];
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];

      # Enable ARM cross-compilation on x86_64
      extra-platforms = [ "aarch64-linux" ];
    };

    # Aggressive garbage collection to manage disk space
    gc = {
      automatic = true;
      dates = "daily";
      options = "--delete-older-than 7d";  # Keep only last 7 days of builds
    };

    # Automatic store optimization
    optimise = {
      automatic = true;
      dates = [ "daily" ];
    };
  };

  # Create a dedicated builder user
  users.users.builder = {
    isNormalUser = true;
    home = "/home/builder";
    description = "Nix remote builder user";
    extraGroups = [ "wheel" ];  # Allow sudo for maintenance
    openssh.authorizedKeys.keys = [
      # SSH keys will be added via SOPS or user-data
    ];
  };

  # SSH daemon configuration
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = lib.mkDefault "no";

      # Performance tuning
      Compression = "yes";

      # Security
      X11Forwarding = false;
      AllowUsers = [ "builder" "admin" ];
    };
  };

  # Optional: nix-serve for binary cache
  # Uncomment to enable serving built packages to other machines
  services.nix-serve = {
    enable = true;
    port = 5000;
    openFirewall = false;  # Managed by Terraform security group

    # Generate signing key on first boot
    secretKeyFile = "/var/lib/nix-serve/cache-private-key.pem";
  };

  # System activation script to ensure nix-serve key exists
  system.activationScripts.nix-serve-key = lib.mkIf config.services.nix-serve.enable ''
    if [ ! -f /var/lib/nix-serve/cache-private-key.pem ]; then
      mkdir -p /var/lib/nix-serve
      ${pkgs.nix}/bin/nix-store --generate-binary-cache-key \
        nixos-builder \
        /var/lib/nix-serve/cache-private-key.pem \
        /var/lib/nix-serve/cache-public-key.pem
      chmod 600 /var/lib/nix-serve/cache-private-key.pem
    fi
  '';

  # Firewall configuration
  networking.firewall = {
    enable = true;
    allowedTCPPorts = [
      22    # SSH
      # 5000 is opened by security group if nix-serve is enabled
    ];
    allowPing = true;
  };

  # System monitoring
  services.prometheus.exporters.node = {
    enable = true;
    port = 9100;
    openFirewall = false;  # Internal only
    enabledCollectors = [
      "cpu"
      "diskstats"
      "filesystem"
      "loadavg"
      "meminfo"
      "netdev"
      "stat"
    ];
  };

  # Automatic system updates (optional, can be disabled)
  system.autoUpgrade = {
    enable = false;  # Disable for production - manual upgrades are safer
    dates = "weekly";
    allowReboot = false;
  };

  # Kernel parameters for better build performance
  boot.kernel.sysctl = {
    # Increase inotify limits for large builds
    "fs.inotify.max_user_watches" = 524288;
    "fs.inotify.max_user_instances" = 512;

    # Network performance
    "net.core.rmem_max" = 134217728;
    "net.core.wmem_max" = 134217728;
    "net.ipv4.tcp_rmem" = "4096 87380 67108864";
    "net.ipv4.tcp_wmem" = "4096 65536 67108864";
  };

  # Tmpfs for /tmp (faster builds)
  boot.tmp.useTmpfs = lib.mkDefault true;

  # Journald configuration - keep logs but don't let them fill disk
  services.journald.extraConfig = ''
    SystemMaxUse=1G
    MaxRetentionSec=1week
  '';

  # Time zone and locale
  time.timeZone = lib.mkDefault "UTC";
  i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";

  # Disable unnecessary services
  documentation.enable = lib.mkDefault false;
  documentation.nixos.enable = lib.mkDefault false;
  documentation.man.enable = lib.mkDefault false;
  documentation.info.enable = lib.mkDefault false;
  documentation.doc.enable = lib.mkDefault false;

  # Don't install default packages
  environment.defaultPackages = lib.mkDefault [];

  # Security
  security.sudo.wheelNeedsPassword = lib.mkDefault false;  # For automation
  security.auditd.enable = true;  # Enable audit logging
}
