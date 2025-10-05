# macOS (Darwin) base configuration
{ config, pkgs, lib, ... }:
{
  # Darwin system version
  system.stateVersion = 5;

  # Allow unfree packages and unsupported systems
  nixpkgs.config.allowUnfree = true;
  nixpkgs.config.allowUnsupportedSystem = true;

  # Disable nix-darwin's Nix management (using Determinate Nix)
  nix.enable = false;

  # Note: Garbage collection is managed by Determinate Nix when nix.enable = false
  # Configure via Determinate Nix's settings instead of nix-darwin

  # Enable zsh and configure homebrew PATH
  programs.zsh.enable = true;
  programs.zsh.shellInit = ''
    # Homebrew
    eval "$(/opt/homebrew/bin/brew shellenv)"
  '';

  # macOS system defaults (can be extended)
  system.defaults = {
    NSGlobalDomain = {
      AppleShowAllExtensions = true;
      InitialKeyRepeat = 14;
      KeyRepeat = 1;
    };
    dock = {
      autohide = true;
      show-recents = false;
    };
    finder = {
      AppleShowAllExtensions = true;
      FXEnableExtensionChangeWarning = false;
    };
  };

  # System-level SSH config for nix-daemon to use linux builders
  environment.etc."ssh/ssh_config.d/100-linux-builder.conf".text = ''
    # ARM64 Linux builder (native, fast)
    Host linux-builder-aarch64
      HostName localhost
      Port 31022
      User builder
      IdentityFile /etc/nix/builder_ed25519
      StrictHostKeyChecking no
      UserKnownHostsFile /dev/null

    # x86_64 Linux builder (emulated, slower) - runs on different port
    Host linux-builder-x86_64
      HostName localhost
      Port 31023
      User builder
      IdentityFile /etc/nix/builder_ed25519_x86
      StrictHostKeyChecking no
      UserKnownHostsFile /dev/null

    # Legacy alias for backwards compatibility
    Host linux-builder
      HostName localhost
      Port 31022
      User builder
      IdentityFile /etc/nix/builder_ed25519
      StrictHostKeyChecking no
      UserKnownHostsFile /dev/null
  '';
}
