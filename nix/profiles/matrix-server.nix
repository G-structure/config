# Matrix Homeserver Profile
# Production Matrix (Synapse) with PostgreSQL, nginx, ACME, and coturn
{ config, lib, pkgs, ... }:

{
  # Options for configuring the Matrix domain
  options = {
    services.matrix.domain = lib.mkOption {
      type = lib.types.str;
      default = "example.com";
      description = "Base domain for Matrix server (user IDs will be @user:domain)";
    };
  };

  config = let
    domain = config.services.matrix.domain;
    synapseHost = "matrix.${domain}";
    turnHost = "turn.${domain}";
    acmeEmail = "admin@${domain}";
    baseUrl = "https://${synapseHost}";

    # JSON bodies for .well-known delegation
    wellKnownClient = builtins.toJSON {
      "m.homeserver".base_url = baseUrl;
    };
    wellKnownServer = builtins.toJSON {
      "m.server" = "${synapseHost}:443";
    };
  in
  {
  # TLS / ACME configuration
  security.acme = {
    acceptTerms = true;
    defaults.email = acmeEmail;
  };

  # PostgreSQL for Synapse (peer auth via local socket)
  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_16;
    ensureDatabases = [ "matrix-synapse" ];
    ensureUsers = [{
      name = "matrix-synapse";
      ensureDBOwnership = true;
    }];
  };

  # Matrix Synapse homeserver
  services.matrix-synapse = {
    enable = true;

    settings = {
      server_name = domain;
      public_baseurl = baseUrl;

      # Listen only on loopback - nginx handles external traffic
      listeners = [{
        port = 8008;
        bind_addresses = [ "127.0.0.1" "::1" ];
        type = "http";
        tls = false;
        x_forwarded = true;
        resources = [{
          names = [ "client" "federation" ];
          compress = true;
        }];
      }];

      # PostgreSQL database via local socket
      database = {
        name = "psycopg2";
        args = {
          user = "matrix-synapse";
          database = "matrix-synapse";
          host = "/run/postgresql";
          cp_min = 5;
          cp_max = 20;
        };
      };

      # TURN configuration for voice/video
      turn_uris = [
        "turn:${turnHost}:3478?transport=udp"
        "turns:${turnHost}:5349?transport=udp"
        "turns:${turnHost}:5349?transport=tcp"
      ];
    };

    # Load secrets from SOPS if available
    extraConfigFiles = lib.optionals (config.sops.secrets ? "matrix/registration.yaml") [
      config.sops.secrets."matrix/registration.yaml".path
    ] ++ lib.optionals (config.sops.secrets ? "matrix/turn.yaml") [
      config.sops.secrets."matrix/turn.yaml".path
    ];
  };

  # nginx reverse proxy with ACME
  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;

    virtualHosts = {
      # Synapse endpoint on matrix.${domain}
      "${synapseHost}" = {
        enableACME = true;
        forceSSL = true;

        locations."/_matrix/".proxyPass = "http://[::1]:8008";
        locations."/_synapse/".proxyPass = "http://[::1]:8008";
      };

      # Apex domain for .well-known delegation
      "${domain}" = {
        enableACME = true;
        forceSSL = true;

        locations."= /.well-known/matrix/server".extraConfig = ''
          add_header Content-Type application/json;
          add_header Access-Control-Allow-Origin *;
          return 200 '${wellKnownServer}';
        '';

        locations."= /.well-known/matrix/client".extraConfig = ''
          add_header Content-Type application/json;
          add_header Access-Control-Allow-Origin *;
          return 200 '${wellKnownClient}';
        '';
      };

      # TURN host (for TLS cert provisioning)
      "${turnHost}" = {
        enableACME = true;
        forceSSL = true;
        locations."/".return = "200 'OK'";
      };
    };
  };

  # coturn (TURN/STUN server for WebRTC)
  services.coturn = {
    enable = true;
    realm = turnHost;
    listening-port = 3478;
    tls-listening-port = 5349;
    use-auth-secret = true;

    # Use SOPS secret if available, otherwise will need manual configuration
    static-auth-secret-file = lib.mkIf (config.sops.secrets ? "turn/secret")
      config.sops.secrets."turn/secret".path;

    # Relay port range for media
    min-port = 49152;
    max-port = 65535;

    # Use ACME certificates
    cert = "${config.security.acme.certs.${turnHost}.directory}/fullchain.pem";
    pkey = "${config.security.acme.certs.${turnHost}.directory}/key.pem";

    no-tcp-relay = false;
    secure-stun = true;
  };

  # Firewall rules for Matrix services
  networking.firewall = {
    allowedTCPPorts = [
      80      # HTTP (ACME challenges)
      443     # HTTPS (nginx)
      5349    # TURN TLS
    ];
    allowedUDPPorts = [
      3478    # TURN
      5349    # TURN TLS
    ];
    allowedUDPPortRanges = [{
      from = 49152;
      to = 65535;
    }];
  };

  # Additional packages useful for Matrix administration
  environment.systemPackages = with pkgs; [
    matrix-synapse  # Includes register_new_matrix_user command
    postgresql
  ];
  };
}
