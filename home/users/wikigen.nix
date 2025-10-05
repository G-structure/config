# WikiGen's home-manager configuration
{ config, pkgs, lib, ... }:
{
  imports = [
    ../../nix/profiles/hardware-security.nix
  ];

  home.stateVersion = "24.11";

  # Shell configuration
  programs.zsh = {
    enable = true;
    enableCompletion = true;
    shellAliases = pkgs.lib.mkIf pkgs.stdenv.isDarwin {
      git-agent = "ledger-agent wikigen@wikigens-MacBook-Pro -- git";
      ssh-agent = "ledger-agent wikigen@wikigens-MacBook-Pro -- ssh";
    };
  };

  # Git configuration
  programs.git = {
    enable = true;
    userName = "Luc Chartier";
    userEmail = "luc@distorted.media";
  };

  # SSH configuration for linux-builder
  programs.ssh = {
    enable = true;
    matchBlocks = {
      "linux-builder" = {
        hostname = "localhost";
        port = 31022;
        user = "builder";
        identityFile = "/etc/nix/builder_ed25519";
        extraOptions = {
          StrictHostKeyChecking = "no";
          UserKnownHostsFile = "/dev/null";
        };
      };
    };
  };

  # Tmux configuration
  programs.tmux = {
    enable = true;
    terminal = "screen-256color";
    historyLimit = 10000;
    mouse = true;
    extraConfig = ''
      # Enable true color support
      set -ga terminal-overrides ",xterm-256color:Tc"

      # Start window numbering at 1
      set -g base-index 1
      setw -g pane-base-index 1

      # Renumber windows sequentially after closing any of them
      set -g renumber-windows on
    '';
  };
}
