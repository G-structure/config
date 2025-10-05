# WikiGen's MacBook Pro configuration
{ config, pkgs, self, ... }:
{
  # Set primary user for homebrew and other user-specific options
  system.primaryUser = "wikigen";

  # User configuration
  users.users.wikigen = {
    name = "wikigen";
    home = "/Users/wikigen";
  };

  # Host-specific packages
  environment.systemPackages = with pkgs; [
    # AI CLI tools (Claude Code, MCP Inspector, etc.)
    self.packages.aarch64-darwin.ai-clis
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

  # Enable x86_64 Linux builder
  services.linux-builder.enableX86_64 = true;

  # Enable Touch ID for sudo authentication (with tmux support)
  security.pam.services.sudo_local = {
    touchIdAuth = true;
    reattach = true;
  };
}
