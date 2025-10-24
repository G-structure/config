# Fully Declarative Matrix Homeserver Profile
# Zero-touch deployment with automated admin user creation
{ config, lib, pkgs, ... }:

let
  # Generate deterministic but secure admin credentials
  # In production, these should come from SOPS secrets
  adminUsername = "admin";
  initialAdminPassword = "CHANGE_ME_ON_FIRST_LOGIN"; # Will be in SOPS

  # Function to create admin user script (needs to be called from config context)
  mkCreateAdminUser = {pkgs, config, registrationSecret}: pkgs.writeShellScriptBin "matrix-create-admin" ''
    #!/usr/bin/env bash
    set -e

    SYNAPSE_URL="http://localhost:8008"
    DOMAIN="${config.services.matrix.domain}"

    # Read registration secret from file if using SOPS, otherwise use generated value
    if [ -f "${config.sops.secrets."matrix/registration_secret".path or "/dev/null"}" ]; then
      REGISTRATION_SECRET=$(cat "${config.sops.secrets."matrix/registration_secret".path}")
    else
      # Fallback to generated secret (for non-SOPS deployments)
      REGISTRATION_SECRET="${registrationSecret}"
    fi

    # Wait for Synapse to be ready (max 60 seconds)
    echo "Waiting for Synapse to be ready..."
    for i in {1..60}; do
      if ${pkgs.curl}/bin/curl -s "$SYNAPSE_URL/_matrix/client/versions" > /dev/null 2>&1; then
        echo "Synapse is ready!"
        break
      fi
      if [ $i -eq 60 ]; then
        echo "Synapse failed to start within 60 seconds"
        exit 1
      fi
      sleep 1
    done

    # Check if admin user already exists
    echo "Checking if admin user exists..."
    if ${pkgs.postgresql}/bin/psql -U matrix-synapse -d matrix-synapse -tAc \
       "SELECT 1 FROM users WHERE name='@${adminUsername}:${DOMAIN}'" | grep -q 1; then
      echo "Admin user already exists, skipping creation"
      exit 0
    fi

    # Create admin user using register_new_matrix_user
    echo "Creating admin user..."
    ${pkgs.expect}/bin/expect <<EOF
    spawn ${pkgs.matrix-synapse}/bin/register_new_matrix_user \
      -k "$REGISTRATION_SECRET" \
      -u "${adminUsername}" \
      -p "${initialAdminPassword}" \
      -a \
      "$SYNAPSE_URL"
    expect eof
    EOF

    echo "Admin user created successfully!"

    # Mark as complete
    touch /var/lib/matrix-synapse/.admin-created
  '';

  # Script to perform additional configuration via Admin API
  configureMatrix = pkgs.writeShellScriptBin "matrix-configure" ''
    #!/usr/bin/env bash
    set -e

    SYNAPSE_URL="http://localhost:8008"
    DOMAIN="${config.services.matrix.domain}"

    # Get admin access token
    echo "Authenticating as admin..."
    ACCESS_TOKEN=$(${pkgs.curl}/bin/curl -s -X POST \
      -H "Content-Type: application/json" \
      -d '{
        "type": "m.login.password",
        "user": "${adminUsername}",
        "password": "${initialAdminPassword}"
      }' \
      "$SYNAPSE_URL/_matrix/client/r0/login" | \
      ${pkgs.jq}/bin/jq -r '.access_token')

    if [ -z "$ACCESS_TOKEN" ] || [ "$ACCESS_TOKEN" = "null" ]; then
      echo "Failed to authenticate as admin"
      exit 1
    fi

    echo "Admin authenticated successfully!"

    # Create additional users from configuration
    ${lib.concatMapStringsSep "\n" (user: ''
      echo "Creating user ${user.name}..."
      ${pkgs.curl}/bin/curl -s -X PUT \
        -H "Authorization: Bearer $ACCESS_TOKEN" \
        -H "Content-Type: application/json" \
        -d '{
          "password": "${user.password}",
          "displayname": "${user.displayname}",
          "admin": ${if user.admin then "true" else "false"}
        }' \
        "$SYNAPSE_URL/_synapse/admin/v2/users/@${user.name}:${DOMAIN}" || true
    '') config.services.matrix.initialUsers}

    # Create rooms
    ${lib.concatMapStringsSep "\n" (room: ''
      echo "Creating room ${room.name}..."
      ROOM_RESPONSE=$(${pkgs.curl}/bin/curl -s -X POST \
        -H "Authorization: Bearer $ACCESS_TOKEN" \
        -H "Content-Type: application/json" \
        -d '{
          "preset": "${room.preset or "private_chat"}",
          "name": "${room.name}",
          "topic": "${room.topic or ""}"
        }' \
        "$SYNAPSE_URL/_matrix/client/r0/createRoom")

      ROOM_ID=$(echo "$ROOM_RESPONSE" | ${pkgs.jq}/bin/jq -r '.room_id')
      echo "Created room $ROOM_ID"

      # Invite users to room
      ${lib.concatMapStringsSep "\n" (user: ''
        ${pkgs.curl}/bin/curl -s -X POST \
          -H "Authorization: Bearer $ACCESS_TOKEN" \
          -H "Content-Type: application/json" \
          -d '{"user_id": "@${user}:${DOMAIN}"}' \
          "$SYNAPSE_URL/_matrix/client/r0/rooms/$ROOM_ID/invite" || true
      '') (room.inviteUsers or [])}
    '') config.services.matrix.initialRooms}

    echo "Matrix configuration complete!"
    touch /var/lib/matrix-synapse/.configured
  '';
in
{
  options = {
    services.matrix = {
      domain = lib.mkOption {
        type = lib.types.str;
        default = "example.com";
        description = "Base domain for Matrix server";
      };

      registrationSharedSecret = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Registration shared secret (should come from SOPS)";
      };

      initialUsers = lib.mkOption {
        type = lib.types.listOf (lib.types.attrs);
        default = [];
        description = "Initial users to create";
        example = [
          {
            name = "alice";
            password = "secure_password";
            displayname = "Alice";
            admin = false;
          }
        ];
      };

      initialRooms = lib.mkOption {
        type = lib.types.listOf (lib.types.attrs);
        default = [];
        description = "Initial rooms to create";
        example = [
          {
            name = "General";
            topic = "General discussion";
            preset = "public_chat";
            inviteUsers = ["alice" "bob"];
          }
        ];
      };

      enableMonitoring = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable Prometheus metrics and health checks";
      };
    };
  };

  config = let
    domain = config.services.matrix.domain;
    synapseHost = "matrix.${domain}";
    turnHost = "turn.${domain}";
    acmeEmail = "admin@${domain}";
    baseUrl = "https://${synapseHost}";

    # Generate registration shared secret if not provided
    registrationSecret = if config.services.matrix.registrationSharedSecret != ""
      then config.services.matrix.registrationSharedSecret
      else builtins.hashString "sha256" "${domain}-registration-${config.networking.hostName}";

    # JSON bodies for .well-known
    wellKnownClient = builtins.toJSON {
      "m.homeserver".base_url = baseUrl;
    };
    wellKnownServer = builtins.toJSON {
      "m.server" = "${synapseHost}:443";
    };

    # Create the admin user script with proper context
    createAdminUser = mkCreateAdminUser {
      inherit pkgs config;
      inherit registrationSecret;
    };
  in
  {
    # Store registration secret for scripts
    services.matrix.registrationSharedSecret = lib.mkDefault registrationSecret;

    # TLS / ACME configuration
    security.acme = {
      acceptTerms = true;
      defaults.email = acmeEmail;
    };

    # PostgreSQL for Synapse (with proper locale settings)
    services.postgresql = {
      enable = true;
      package = pkgs.postgresql_16;

      # CRITICAL: Matrix requires specific locale settings
      # Database MUST be created with C locale for proper operation
      initdbArgs = [
        "--encoding=UTF8"
        "--locale=C"
        "--lc-collate=C"
        "--lc-ctype=C"
      ];

      ensureDatabases = [ "matrix-synapse" ];
      ensureUsers = [{
        name = "matrix-synapse";
        ensureDBOwnership = true;
      }];

      # Performance and backup settings
      settings = {
        # Connection pooling
        max_connections = 200;

        # Memory settings (adjust based on available RAM)
        shared_buffers = "256MB";
        effective_cache_size = "1GB";
        maintenance_work_mem = "64MB";
        work_mem = "4MB";

        # Checkpoint settings
        checkpoint_completion_target = 0.9;
        wal_buffers = "16MB";
        min_wal_size = "1GB";
        max_wal_size = "2GB";

        # Query planner
        default_statistics_target = 100;
        random_page_cost = 1.1;
        effective_io_concurrency = 200;

        # Backup
        archive_mode = "on";
        archive_command = "test ! -f /var/backup/postgresql/%f && cp %p /var/backup/postgresql/%f";
      };
    };

    # Matrix Synapse homeserver
    services.matrix-synapse = {
      enable = true;

      settings = {
        server_name = domain;
        public_baseurl = baseUrl;

        # CRITICAL SECURITY KEYS - Must be set to prevent vulnerabilities!
        # These should come from SOPS in production
        macaroon_secret_key = config.sops.placeholder."matrix/macaroon_secret_key" or
          (builtins.hashString "sha256" "${domain}-macaroon-${config.networking.hostName}");
        form_secret = config.sops.placeholder."matrix/form_secret" or
          (builtins.hashString "sha256" "${domain}-form-${config.networking.hostName}");

        # Registration settings (use file path for security)
        enable_registration = false;  # Closed registration
        registration_shared_secret_path = lib.mkIf (config.sops.secrets ? "matrix/registration_secret")
          config.sops.secrets."matrix/registration_secret".path;

        # File upload size limit (must match nginx client_max_body_size)
        max_upload_size = "50M";

        # Admin API access (only from localhost)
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

        # Database (with proper connection pooling)
        database = {
          name = "psycopg2";
          args = {
            user = "matrix-synapse";
            database = "matrix-synapse";
            host = "/run/postgresql";  # Unix socket for better performance

            # Connection pool settings (tuned for production)
            cp_min = 5;
            cp_max = 10;  # Recommended by Matrix docs

            # Keepalive settings to prevent connection drops
            keepalives = 1;
            keepalives_idle = 30;
            keepalives_interval = 10;
            keepalives_count = 5;
          };
        };

        # TURN configuration
        turn_uris = [
          "turn:${turnHost}:3478?transport=udp"
          "turns:${turnHost}:5349?transport=udp"
          "turns:${turnHost}:5349?transport=tcp"
        ];

        # Performance settings
        event_cache_size = "50K";

        # Monitoring
        enable_metrics = config.services.matrix.enableMonitoring;

        # Retention policy (optional)
        retention = {
          enabled = true;
          default_policy = {
            min_lifetime = "1d";
            max_lifetime = "365d";
          };
        };

        # Rate limiting
        rc_message = {
          per_second = 5;
          burst_count = 10;
        };

        # Security
        bcrypt_rounds = 12;
        allow_guest_access = false;

        # Federation
        federation_domain_whitelist = [];  # Empty = allow all
      };

      # Load SOPS secrets if available
      extraConfigFiles = lib.optionals (config.sops.secrets ? "matrix/config.yaml") [
        config.sops.secrets."matrix/config.yaml".path
      ];
    };

    # Systemd service to create admin user
    systemd.services.matrix-synapse-admin-init = {
      description = "Initialize Matrix Synapse admin user";
      after = [ "matrix-synapse.service" "postgresql.service" "network-online.target" ];
      wants = [ "matrix-synapse.service" ];
      requires = [ "postgresql.service" ];  # Hard dependency on PostgreSQL
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "matrix-synapse";
        Group = "matrix-synapse";

        # Only run if not already initialized
        ConditionPathExists = "!/var/lib/matrix-synapse/.admin-created";

        ExecStart = "${createAdminUser}/bin/matrix-create-admin";
      };
    };

    # Systemd service for additional configuration
    systemd.services.matrix-synapse-configure = lib.mkIf
      (config.services.matrix.initialUsers != [] ||
       config.services.matrix.initialRooms != []) {
      description = "Configure Matrix Synapse via Admin API";
      after = [ "matrix-synapse-admin-init.service" ];
      wants = [ "matrix-synapse-admin-init.service" ];
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "matrix-synapse";
        Group = "matrix-synapse";

        # Only run if not already configured
        ConditionPathExists = "!/var/lib/matrix-synapse/.configured";

        ExecStart = "${configureMatrix}/bin/matrix-configure";
      };
    };

    # Health check service
    systemd.services.matrix-synapse-health = lib.mkIf config.services.matrix.enableMonitoring {
      description = "Matrix Synapse health check";
      after = [ "matrix-synapse.service" ];

      serviceConfig = {
        Type = "oneshot";
        ExecStart = pkgs.writeShellScript "matrix-health-check" ''
          ${pkgs.curl}/bin/curl -f http://localhost:8008/_matrix/client/versions || exit 1
        '';
      };
    };

    systemd.timers.matrix-synapse-health = lib.mkIf config.services.matrix.enableMonitoring {
      description = "Matrix Synapse health check timer";
      wantedBy = [ "timers.target" ];

      timerConfig = {
        OnBootSec = "5min";
        OnUnitActiveSec = "5min";
      };
    };

    # nginx configuration
    services.nginx = {
      enable = true;
      recommendedProxySettings = true;
      recommendedTlsSettings = true;
      recommendedOptimisation = true;
      recommendedGzipSettings = true;

      # Global settings
      clientMaxBodySize = "50M";  # Must match Synapse max_upload_size

      virtualHosts = {
        "${synapseHost}" = {
          enableACME = true;
          forceSSL = true;

          # Increase timeouts for large media uploads
          extraConfig = ''
            client_body_timeout 30s;
            client_header_timeout 30s;
            proxy_read_timeout 600s;
            proxy_send_timeout 600s;
          '';

          # Matrix client-server API
          locations."/_matrix/" = {
            proxyPass = "http://[::1]:8008";
            extraConfig = ''
              proxy_set_header X-Forwarded-For $remote_addr;
              proxy_set_header X-Forwarded-Proto $scheme;
              proxy_set_header Host $host;

              # Disable buffering for SSE (Server-Sent Events)
              proxy_buffering off;
              proxy_read_timeout 600s;

              client_max_body_size 50M;
            '';
          };

          # Synapse admin API
          locations."/_synapse/" = {
            proxyPass = "http://[::1]:8008";
            extraConfig = ''
              proxy_set_header X-Forwarded-For $remote_addr;
              proxy_set_header X-Forwarded-Proto $scheme;
              proxy_set_header Host $host;

              # Restrict admin API to localhost only (security best practice)
              allow 127.0.0.1;
              allow ::1;
              deny all;

              client_max_body_size 50M;
            '';
          };

          # Monitoring endpoint
          locations."/_health" = lib.mkIf config.services.matrix.enableMonitoring {
            proxyPass = "http://[::1]:8008/_matrix/client/versions";
            extraConfig = ''
              access_log off;
            '';
          };
        };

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

        "${turnHost}" = {
          enableACME = true;
          forceSSL = true;
          locations."/".return = "200 'OK'";
        };
      };
    };

    # coturn TURN server
    # WARNING: TURN servers behind NAT are known to have issues!
    # For production, deploy TURN on a server with a direct public IP
    services.coturn = {
      enable = true;
      realm = turnHost;
      listening-port = 3478;
      tls-listening-port = 5349;
      use-auth-secret = true;

      static-auth-secret-file = lib.mkIf (config.sops.secrets ? "turn/secret")
        config.sops.secrets."turn/secret".path;

      # Port range for media relay
      min-port = 49152;
      max-port = 65535;

      # TLS certificates from ACME
      cert = "${config.security.acme.certs.${turnHost}.directory}/fullchain.pem";
      pkey = "${config.security.acme.certs.${turnHost}.directory}/key.pem";

      # Additional settings for better NAT traversal
      no-tcp-relay = false;
      secure-stun = true;

      # For servers behind NAT (not recommended but sometimes necessary)
      # external-ip = "PUBLIC_IP/PRIVATE_IP";  # Uncomment and set if behind NAT
    };

    # Firewall
    networking.firewall = {
      allowedTCPPorts = [ 80 443 5349 ];
      allowedUDPPorts = [ 3478 5349 ];
      allowedUDPPortRanges = [{
        from = 49152;
        to = 65535;
      }];
    };

    # Backup script (runs daily)
    systemd.services.matrix-backup = {
      description = "Backup Matrix data";

      serviceConfig = {
        Type = "oneshot";
        User = "postgres";

        ExecStart = pkgs.writeShellScript "matrix-backup" ''
          set -e
          BACKUP_DIR="/var/backup/matrix"
          mkdir -p "$BACKUP_DIR"

          # Backup database
          ${pkgs.postgresql}/bin/pg_dump matrix-synapse | \
            ${pkgs.gzip}/bin/gzip > "$BACKUP_DIR/matrix-synapse-$(date +%Y%m%d).sql.gz"

          # Keep only last 7 backups
          find "$BACKUP_DIR" -name "*.sql.gz" -mtime +7 -delete
        '';
      };
    };

    systemd.timers.matrix-backup = {
      description = "Matrix backup timer";
      wantedBy = [ "timers.target" ];

      timerConfig = {
        OnCalendar = "daily";
        Persistent = true;
      };
    };

    # CloudWatch metrics (if on AWS)
    systemd.services.matrix-metrics-cloudwatch = lib.mkIf config.services.matrix.enableMonitoring {
      description = "Push Matrix metrics to CloudWatch";
      after = [ "matrix-synapse.service" ];

      serviceConfig = {
        Type = "oneshot";

        ExecStart = pkgs.writeShellScript "push-metrics" ''
          # Get Synapse metrics
          METRICS=$(${pkgs.curl}/bin/curl -s http://localhost:8008/_synapse/metrics)

          # Parse and send to CloudWatch (simplified example)
          # In production, use a proper metrics collector
          echo "$METRICS" | ${pkgs.gnugrep}/bin/grep -E "^synapse_" || true
        '';
      };
    };

    systemd.timers.matrix-metrics-cloudwatch = lib.mkIf config.services.matrix.enableMonitoring {
      description = "Push metrics timer";
      wantedBy = [ "timers.target" ];

      timerConfig = {
        OnUnitActiveSec = "1min";
        OnBootSec = "1min";
      };
    };

    # Packages
    environment.systemPackages = with pkgs; [
      matrix-synapse
      postgresql
      jq
      curl
      expect
    ];
  };
}