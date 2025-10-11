{ config, pkgs, lib, ... }:

{
  # Add docker-builder script to PATH
  environment.systemPackages = [
    (pkgs.writeScriptBin "docker-builder" (builtins.readFile ../../../scripts/docker-builder))
  ];

  # SSH configuration for Docker builder
  environment.etc."ssh/ssh_config.d/101-docker-builder.conf".text = ''
    Host docker-builder-x86
      User root
      Hostname localhost
      Port 2222
      IdentityFile /etc/nix/builder_ed25519
      StrictHostKeyChecking no
      UserKnownHostsFile /dev/null
  '';

  # Note: Docker builder is registered in linux-builder.nix to avoid conflicts
}
