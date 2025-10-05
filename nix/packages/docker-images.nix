# Docker Images using streamLayeredImage for optimized builds
{ pkgs, self, system, ... }:

{
  # Ledger Agent Docker image
  ledger-agent-docker = pkgs.dockerTools.streamLayeredImage {
    name = "ledger-agent";
    tag = self.shortRev or "latest";
    maxLayers = 120; # Optimize layer caching

    contents = with pkgs; [
      ledger-agent
      cacert
      fakeNss # Required for user/group resolution
      coreutils
      bash
    ];

    config = {
      Entrypoint = [ "${pkgs.ledger-agent}/bin/ledger-agent" ];
      WorkingDir = "/app";
      User = "1000:1000";
      Env = [
        "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
        "NIX_SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
      ];
      ExposedPorts = {
        "8080/tcp" = {};
      };
    };
  };

  # AI CLIs Docker image
  ai-clis-docker = pkgs.dockerTools.streamLayeredImage {
    name = "ai-clis";
    tag = self.shortRev or "latest";
    maxLayers = 100;

    contents = with pkgs; [
      (callPackage ./ai-clis.nix {})
      cacert
      git
      curl
      wget
      jq
      bash
      coreutils
    ];

    config = {
      Entrypoint = [ "/bin/bash" ];
      WorkingDir = "/workspace";
      Env = [
        "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
        "PATH=/bin:/usr/bin:${pkgs.git}/bin:${pkgs.curl}/bin"
      ];
      Volumes = {
        "/workspace" = {};
      };
    };
  };

  # Minimal development container
  dev-container = pkgs.dockerTools.streamLayeredImage {
    name = "nix-dev";
    tag = self.shortRev or "latest";
    maxLayers = 150;

    contents = with pkgs; [
      # Core tools
      bashInteractive
      coreutils
      gnugrep
      gnused
      gawk
      findutils

      # Development tools
      git
      vim
      tmux
      curl
      wget
      jq
      yq
      tree
      htop

      # Nix tools
      nix
      direnv

      # Certificates
      cacert
      fakeNss
    ];

    config = {
      Cmd = [ "/bin/bash" ];
      WorkingDir = "/workspace";
      Env = [
        "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
        "NIX_SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
        "LANG=C.UTF-8"
      ];
      Volumes = {
        "/workspace" = {};
      };
    };
  };
}