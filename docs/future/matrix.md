Awesome project. Here’s a clean, production-ish way to add a Matrix homeserver (Synapse) + PostgreSQL + nginx + ACME + TURN (coturn) to your EC2 box — all declaratively with Nix. I wrote it to drop straight into your repo’s module layout (e.g., `nix/modules` / `nix/profiles` like in `G-structure/config`). I use **well-known delegation**, so you don’t have to expose 8448 to the internet; federation will come in over 443. ([matrix-org.github.io][1])

---

# 1) Drop-in NixOS module

Create a file like `nix/profiles/matrix-server.nix`:

```nix
# nix/profiles/matrix-server.nix
{ config, lib, pkgs, inputs ? {}, ... }:

let
  # --- EDIT THESE THREE VALUES ---
  domain      = "example.com";               # Your Matrix server_name (user IDs look like @you:${domain})
  synapseHost = "matrix.${domain}";          # Where Synapse is actually served (behind nginx)
  turnHost    = "turn.${domain}";            # TURN/STUN hostname
  acmeEmail   = "admin@${domain}";           # Let's Encrypt email
  baseUrl     = "https://${synapseHost}";
  # --------------------------------

  # JSON bodies for .well-known; nginx will "return 200" with these.
  wellKnownClient = builtins.toJSON {
    "m.homeserver".base_url = baseUrl;
  };
  wellKnownServer = builtins.toJSON {
    "m.server" = "${synapseHost}:443";
  };
in
{
  imports = [
    # If you already use sops-nix, keep this; otherwise add sops-nix to your flake inputs.
    # inputs.sops-nix.nixosModules.sops
  ];

  # --- TLS / ACME ---
  security.acme = {
    acceptTerms = true;
    defaults.email = acmeEmail;
  };

  # --- PostgreSQL for Synapse (peer auth via local socket) ---
  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_16;
    ensureDatabases = [ "matrix-synapse" ];
    ensureUsers = [{
      # With peer auth, Synapse runs as user "matrix-synapse" and can access DB "matrix-synapse".
      name = "matrix-synapse";
      ensureDBOwnership = true;
    }];
    # peer/ident auth via unix socket is the default on NixOS; no password needed for the matching OS user.
  };

  # --- Synapse (Matrix homeserver) ---
  services.matrix-synapse = {
    enable = true;

    # Core settings
    settings = {
      server_name    = domain;       # UX-friendly user IDs like @alice:${domain}
      public_baseurl = baseUrl;      # Must match what clients use
      # Listen only on loopback; nginx reverse-proxies.
      listeners = [{
        port = 8008; bind_addresses = [ "127.0.0.1" "::1" ];
        type = "http"; tls = false; x_forwarded = true;
        resources = [{ names = [ "client" "federation" ]; compress = true; }];
      }];

      # Database (PostgreSQL via local socket)
      database = {
        name = "psycopg2";
        args = {
          user     = "matrix-synapse";
          database = "matrix-synapse";
          host     = "/run/postgresql";
          cp_min   = 5;
          cp_max   = 20;
        };
      };

      # TURN for voice/video — URIs are public; secret lives in a separate file via sops
      turn_uris = [
        "turn:${turnHost}:3478?transport=udp"
        "turns:${turnHost}:5349?transport=udp"
        "turns:${turnHost}:5349?transport=tcp"
      ];
      # We'll supply the shared secret via an extra config file so it doesn't end up in the Nix store.
      # (see extraConfigFiles and sops.secrets below)
    };

    # Keep sensitive keys out of the world-readable store:
    #  - registration_shared_secret (for bootstrapping admin via CLI)
    #  - turn_shared_secret (for short-lived TURN creds)
    extraConfigFiles = [
      config.sops.secrets."matrix/registration.yaml".path
      config.sops.secrets."matrix/turn.yaml".path
    ];
  };

  # --- nginx reverse proxy + ACME + well-known delegation ---
  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;

    virtualHosts = {
      # Synapse endpoint on matrix.${domain}
      "${synapseHost}" = {
        enableACME = true;
        forceSSL   = true;

        # Proxy Matrix APIs to Synapse
        locations."/_matrix/".proxyPass  = "http://[::1]:8008";
        locations."/_synapse/".proxyPass = "http://[::1]:8008";
        # (Optional) Serve Element Web here, e.g., locations."/element/".alias = pkgs.element-web + "/";
      };

      # Apex vhost only serves well-known files for federation & client autoconfig
      "${domain}" = {
        enableACME = true;
        forceSSL   = true;

        # /.well-known/matrix/server
        locations."= /.well-known/matrix/server".extraConfig = ''
          add_header Content-Type application/json;
          return 200 '${wellKnownServer}';
        '';

        # /.well-known/matrix/client
        locations."= /.well-known/matrix/client".extraConfig = ''
          add_header Content-Type application/json;
          return 200 '${wellKnownClient}';
        '';
      };

      # TURN host (TLS for 5349)
      "${turnHost}" = {
        enableACME = true;
        forceSSL   = true;
        # no content — coturn handles traffic directly; nginx here is just to mint certs we’ll read from ACME dir.
        locations."/".return = "200 OK";
      };
    };
  };

  # --- CoTURN (TURN/STUN for WebRTC) ---
  services.coturn = {
    enable = true;
    realm = turnHost;
    listening-port     = 3478;
    tls-listening-port = 5349;
    use-auth-secret = true;
    # Secret is delivered via sops; coturn reads it at runtime:
    static-auth-secret-file = config.sops.secrets."turn/secret".path;

    # Relay ports for media; match firewall rules below
    min-port = 49152;
    max-port = 65535;

    # Use the ACME cert issued for turn.${domain}
    cert = "${config.security.acme.certs.${turnHost}.directory}/fullchain.pem";
    pkey = "${config.security.acme.certs.${turnHost}.directory}/key.pem";

    no-tcp-relay = false;   # allow TCP as a fallback
    secure-stun  = true;
  };

  # --- Secrets via sops-nix (adjust paths to your repo) ---
  # Create encrypted files:
  #   secrets/matrix/registration.yaml  :  registration_shared_secret: "YOUR_LONG_RANDOM"
  #   secrets/matrix/turn.yaml          :  turn_shared_secret: "YOUR_LONG_RANDOM"
  #   secrets/turn/secret               :  YOUR_LONG_RANDOM
  # (All three should use the *same* value for the TURN secret; registration secret can be different.)
  sops.secrets = {
    "matrix/registration.yaml" = {
      sopsFile = ./secrets/matrix/registration.yaml;
      owner = "matrix-synapse";
      group = "matrix-synapse";
      mode  = "0400";
    };
    "matrix/turn.yaml" = {
      sopsFile = ./secrets/matrix/turn.yaml;
      owner = "matrix-synapse";
      group = "matrix-synapse";
      mode  = "0400";
    };
    "turn/secret" = {
      sopsFile = ./secrets/turn/secret;
      owner = "turnserver";
      group = "turnserver";
      mode  = "0400";
    };
  };

  # --- Firewall (EC2 SG must also allow these; see step 3) ---
  networking.firewall = {
    allowedTCPPorts = [ 80 443 5349 ];
    allowedUDPPorts = [ 3478 5349 ];
    allowedUDPPortRanges = [{ from = 49152; to = 65535; }];
    # If you do NOT use .well-known, also open 8448 (federation). With .well-known you can skip it.
  };
}
```

**Why these choices?**

* Synapse + PostgreSQL is the recommended production combo; SQLite is not advised at scale. ([matrix-org.github.io][2])
* We proxy only on loopback (nginx handles TLS) and expose `.well-known` on the apex to **delegate** federation to `matrix.${domain}:443`, avoiding raw 8448 on the internet. ([matrix-org.github.io][1])
* We keep secrets out of the Nix store (`extraConfigFiles` + sops-nix), which is the pattern recommended by the NixOS docs for sensitive Synapse settings like `registration_shared_secret`. ([nixos.org][3])
* TURN is required for reliable voice/video; Synapse uses a **shared secret** with coturn to mint short-lived credentials (`turn_shared_secret` + `turn_uris`). ([matrix-org.github.io][4])

---

# 2) Wire it into your host

In your EC2 host module (the one you pasted), just import the module and set the domain knobs:

```nix
# hosts/ec2-prod.nix (or similar)
{ config, pkgs, lib, inputs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../nix/profiles/matrix-server.nix
    # inputs.sops-nix.nixosModules.sops   # if not globally imported already
  ];

  # Keep your existing bits:
  nixpkgs.config.allowUnfree = true;
  networking.hostName = "ec2-prod";

  # ...your admin user & packages...

  # Keep Docker if you need it for other workloads; Synapse runs natively here.
  virtualisation.docker.enable = true;

  system.stateVersion = "24.05";
}
```

If you use flakes, also ensure `inputs.sops-nix` is present and `nixosConfigurations.ec2-prod = lib.nixosSystem { modules = [ ... ]; };`.

---

# 3) AWS bits you must do outside Nix

**Elastic IP + DNS (Route 53)**

* Allocate an **Elastic IP** and associate it to the instance so your TLS certs don’t break on reboots. ([AWS Documentation][5])
* In Route 53, create **A** (and ideally **AAAA**) records for:

  * `example.com` → your EIP
  * `matrix.example.com` → your EIP
  * `turn.example.com` → your EIP
    (Console → Hosted zone → “Create record”.) ([AWS Documentation][6])

**Security group**
Allow inbound:

* TCP **80**, **443** (nginx / ACME)
* UDP **3478**, TCP+UDP **5349** (TURN)
* UDP ephemeral **49152–65535** (TURN relays)
  You can do this in EC2 → Security Groups → *Inbound rules*. ([AWS Documentation][7])

---

# 4) Secrets (sops-nix)

Encrypt three files in your repo, matching the paths used above:

```
secrets/matrix/registration.yaml   # contents:  registration_shared_secret: "<64+ random>"
secrets/matrix/turn.yaml           # contents:  turn_shared_secret: "<64+ random>"
secrets/turn/secret                # contents:  <same 64+ random as above>
```

The registration secret is just for bootstrapping an admin via CLI. The TURN secret must match on **both** Synapse and coturn. Using `extraConfigFiles` keeps those values out of the world-readable Nix store, which the NixOS manual recommends for Synapse secrets. ([nixos.org][3])

---

# 5) Deploy & bootstrap

1. Rebuild:

```
sudo nixos-rebuild switch --flake .#ec2-prod
```

2. Create an admin user (uses the **registration_shared_secret**):

```
sudo -u matrix-synapse \
  ${pkgs.matrix-synapse}/bin/register_new_matrix_user \
  -k "$(yq -r '.registration_shared_secret' /run/secrets/matrix/registration.yaml)" \
  -a -u admin http://localhost:8008
```

(You can also use the Admin API; the CLI is the standard quick bootstrap. ([matrix-org.github.io][8]))

3. Test federation
   Open the **Matrix Federation Tester**, enter your `server_name` (the apex, e.g., `example.com`). You should see green checks if `.well-known` is correct and TLS works. ([federationtester.matrix.org][9])

---

# 6) Notes, gotchas, and options

* **PostgreSQL auth model**: The NixOS module defaults to peer/ident over the local socket, so the `matrix-synapse` **system user** maps to the DB role of the same name. No password required. Keep Synapse connecting to `/run/postgresql` as shown. ([nixos.org][3])
* **Don’t split YAML “blocks” across multiple `extraConfigFiles`**: put all keys of a given block in one file (secrets can be their own tiny files). This avoids Synapse config parsing pitfalls when combining files. ([GitHub][10])
* **Why delegation?** By returning JSON at `https://example.com/.well-known/matrix/server` that points to `matrix.example.com:443`, other servers learn where to federate without requiring public 8448. ([matrix-org.github.io][1])
* **TURN ports**: Open 3478/udp (plain) and 5349/tcp+udp (TLS). Also the relay range (49152–65535/udp). Synapse references your TURN via `turn_uris` and signs credentials with `turn_shared_secret`. ([matrix-org.github.io][4])
* **Element Web (optional)**: Add `pkgs.element-web` and serve it at, say, `/element/` on `matrix.${domain}`:

  ```nix
  services.nginx.virtualHosts."${synapseHost}".locations."/element/".alias = pkgs.element-web + "/";
  ```

  (You can also customize its config, but this is the quickest path. ([NixOS Discourse][11]))
* **Workers/Redis later**: If you need more scale, Synapse workers + Redis are supported via `services.matrix-synapse.workers`. Start simple; add workers when needed. ([MyNixOS][12])

---

# 7) Quick checklist

* [ ] Elastic IP associated to EC2 & DNS A/AAAA for `example.com`, `matrix.example.com`, `turn.example.com`. ([AWS Documentation][5])
* [ ] Security group allows 80/443 TCP; 3478 UDP; 5349 TCP+UDP; 49152–65535 UDP. ([AWS Documentation][7])
* [ ] `nixos-rebuild switch` succeeded; `matrix-synapse`, `nginx`, and `coturn` services are active.
* [ ] Federation tester is **green** for `example.com`. ([federationtester.matrix.org][9])

If you want, I can tailor the module to your exact flake layout (and wire in your existing `ec2-prod` config), or add a tiny Terraform snippet for the Route 53 records + security group to match the ports above.

[1]: https://matrix-org.github.io/synapse/latest/delegate.html?utm_source=chatgpt.com "Delegation - Synapse - GitHub Pages"
[2]: https://matrix-org.github.io/synapse/latest/postgres.html?utm_source=chatgpt.com "Using Postgres - Synapse - GitHub Pages"
[3]: https://nixos.org/manual/nixos/stable/?utm_source=chatgpt.com "NixOS Manual"
[4]: https://matrix-org.github.io/synapse/latest/turn-howto.html?utm_source=chatgpt.com "Configuring a Turn Server - Synapse - GitHub Pages"
[5]: https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/elastic-ip-addresses-eip.html?utm_source=chatgpt.com "Elastic IP addresses"
[6]: https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resource-record-sets-creating.html?utm_source=chatgpt.com "Creating records by using the Amazon Route 53 console"
[7]: https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/changing-security-group.html?utm_source=chatgpt.com "Change the security groups for your Amazon EC2 instance"
[8]: https://matrix-org.github.io/synapse/latest/usage/administration/admin_api/index.html?utm_source=chatgpt.com "Admin API - Synapse - GitHub Pages"
[9]: https://federationtester.matrix.org/?utm_source=chatgpt.com "Matrix Federation Tester"
[10]: https://github.com/element-hq/synapse/issues/17677?utm_source=chatgpt.com "config blocks are read only from the last configuration file ..."
[11]: https://discourse.nixos.org/t/cant-configure-element-web/13525?utm_source=chatgpt.com "Can't configure element-web - Help"
[12]: https://mynixos.com/nixpkgs/option/services.matrix-synapse.workers?utm_source=chatgpt.com "services.matrix-synapse.workers"
