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
}
