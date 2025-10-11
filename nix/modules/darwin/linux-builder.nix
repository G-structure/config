# Linux builder launchd services
{ config, pkgs, lib, ... }:

let
  # Custom x86_64 builder with x86_64 emulation via QEMU
  linux-builder-x86 = pkgs.darwin.linux-builder.override {
    modules = [{
      virtualisation.darwin-builder.hostPort = 31023;
      # Enable x86_64 emulation on aarch64 host using QEMU
      boot.binfmt.emulatedSystems = ["x86_64-linux"];
    }];
  };
in
{
  # ARM64 Linux builder (port 31022)
  launchd.daemons.linux-builder-aarch64 = {
    script = ''
      exec ${pkgs.darwin.linux-builder}/bin/create-builder
    '';

    serviceConfig = {
      KeepAlive = true;
      RunAtLoad = true;
      WorkingDirectory = "/var/lib/linux-builder-aarch64";
      StandardOutPath = "/var/log/linux-builder-aarch64.log";
      StandardErrorPath = "/var/log/linux-builder-aarch64.log";
    };
  };

  # x86_64 Linux builder (port 31023)
  launchd.daemons.linux-builder-x86 = {
    script = ''
      exec ${linux-builder-x86}/bin/create-builder
    '';

    serviceConfig = {
      KeepAlive = true;
      RunAtLoad = true;
      WorkingDirectory = "/var/lib/linux-builder-x86";
      StandardOutPath = "/var/log/linux-builder-x86.log";
      StandardErrorPath = "/var/log/linux-builder-x86.log";
    };
  };

  # SSH configuration for builders
  environment.etc."ssh/ssh_config.d/100-linux-builder.conf".text = ''
    Host linux-builder-aarch64
      User builder
      Hostname localhost
      HostKeyAlias linux-builder
      Port 31022
      IdentityFile /etc/nix/builder_ed25519
      StrictHostKeyChecking no

    Host linux-builder-x86
      User builder
      Hostname localhost
      HostKeyAlias linux-builder-x86
      Port 31023
      IdentityFile /etc/nix/builder_ed25519
      StrictHostKeyChecking no
  '';

  # Register builders with Nix (for Determinate Nix)
  environment.etc."nix/machines".text = ''
    linux-builder-aarch64 aarch64-linux /etc/nix/builder_ed25519 10 1 kvm,benchmark,big-parallel - c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUpCV2N4Yi9CbGFxdDFhdU90RStGOFFVV3JVb3RpQzVxQktorVXVFV2RWQ2Igcm9vdEBuaXhvcwo=
    linux-builder-x86 x86_64-linux /etc/nix/builder_ed25519 10 1 kvm,benchmark,big-parallel - c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUpCV2N4Yi9CbGFxdDFhdU90RStGOFFVV3JVb3RpQzVxQktorVXVFV2RWQ2Igcm9vdEBuaXhvcwo=
  '';

  environment.etc."nix/nix.custom.conf".text = ''
    builders-use-substitutes = true
  '';

  system.activationScripts.preActivation.text = ''
    mkdir -p /var/lib/linux-builder-aarch64
    mkdir -p /var/lib/linux-builder-x86
  '';

  # Fix builder key permissions so users can read it
  system.activationScripts.postActivation.text = ''
    if [ -f /etc/nix/builder_ed25519 ]; then
      chmod 644 /etc/nix/builder_ed25519
      chown root:wheel /etc/nix/builder_ed25519
    fi
  '';
}
