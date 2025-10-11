# macOS (Darwin) base configuration
{ config, pkgs, lib, ... }:
{
  # Darwin system version
  system.stateVersion = 5;

  # Allow unfree packages and unsupported systems
  nixpkgs.config.allowUnfree = true;
  nixpkgs.config.allowUnsupportedSystem = true;

  # Enable nix-darwin's Nix management (needed for linux-builder)
  nix.enable = false;

  # Basic Nix settings
  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
  };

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

}
