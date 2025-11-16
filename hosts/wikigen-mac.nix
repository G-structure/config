# WikiGen's MacBook Pro configuration
{ config, pkgs, self, lib, ... }:
{
  # Set primary user for homebrew and other user-specific options
  system.primaryUser = "wikigen";

  # SOPS secrets for development tools (only if secrets are enabled)
  sops.secrets."foundry/etherscan_api_key" = lib.mkIf config.sops.enableSecrets {
    mode = "0600";
    owner = "wikigen";
  };

  # User configuration
  users.users.wikigen = {
    name = "wikigen";
    home = "/Users/wikigen";
  };

  # Host-specific packages
  environment.systemPackages = with pkgs; [
    # AI CLI tools (Claude Code, MCP Inspector, etc.)
    # TODO: Fix ai-clis package-lock.json issue
    # self.packages.aarch64-darwin.ai-clis

    # Java for shadow-cljs (ClojureScript compiler)
    jdk21

    # Clojure tools
    clojure
    clj-kondo
    babashka
    nodejs
  ];

  # Enable Colima container runtime
  services.colima = {
    enable = true;
    profile = "default";
    cpu = 4;
    memory = 8;
    disk = 100;
    runtime = "docker";
    autoStart = true;
  };

  # Enable Touch ID for sudo authentication (with tmux support)
  security.pam.services.sudo_local = {
    touchIdAuth = true;
    reattach = true;
  };
}
