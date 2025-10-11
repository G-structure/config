---
title: Matrix Homeserver Deployment
description: Deploy a production Matrix homeserver (Synapse) on EC2 using our existing infrastructure
---

# Matrix Homeserver on EC2

This guide shows how to deploy a production-ready Matrix homeserver (Synapse) with PostgreSQL, nginx, ACME TLS, and TURN (coturn) using our existing EC2 image build infrastructure. The setup uses **well-known delegation** for federation over port 443 (no need to expose 8448).

## Architecture Overview

- **Synapse**: Matrix homeserver
- **PostgreSQL 16**: Production database (peer auth via socket)
- **nginx**: Reverse proxy with ACME TLS certificates
- **coturn**: TURN/STUN server for voice/video calls
- **SOPS**: Secret management with Ledger GPG encryption

## 1. Create the Matrix Profile Module

Create `nix/profiles/matrix-server.nix`:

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

## 2. Update EC2 Instance Configuration

Modify `hosts/ec2-instance.nix` to include the Matrix profile:

```nix
# hosts/ec2-instance.nix
{ config, pkgs, lib, ... }:
{
  imports = [
    ../nix/modules/cloud/ec2-base.nix    # Your existing EC2 base
    ../nix/profiles/matrix-server.nix    # Add Matrix server profile
  ];

  # Existing configuration
  nixpkgs.config.allowUnfree = true;
  networking.hostName = "matrix-prod";   # Consider a descriptive hostname

  # Admin user with SSH keys
  users.users.admin = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      # Add your SSH public keys from SOPS or directly
    ];
  };

  # Production packages (keep existing)
  environment.systemPackages = with pkgs; [
    docker docker-compose
    kubectl awscli2 terraform
    git vim tmux htop curl wget jq
  ];

  # Firewall rules (Matrix ports added by profile)
  networking.firewall.allowedTCPPorts = [
    80 443    # HTTP/HTTPS (nginx)
    5349      # TURN TLS
  ];

  virtualisation.docker = {
    enable = true;
    enableOnBoot = true;
  };

  system.stateVersion = "24.05";
}
```

## 3. Build the EC2 AMI

Build the AMI with Matrix server included using our existing infrastructure:

```bash
# For x86_64 (standard EC2 instances)
nix build .#packages.x86_64-linux.ec2-image

# For ARM64 (Graviton instances - more cost-effective)
nix build .#packages.aarch64-linux.ec2-image-arm
```

### Using the Linux Builder (macOS)

If building from macOS, the Linux builder will handle cross-compilation:

```bash
# Check builder status first
ssh -p 31022 -i /etc/nix/builder_ed25519 builder@localhost

# Build the AMI
nix build .#packages.aarch64-linux.ec2-image-arm

# The resulting AMI will be in ./result/
ls -la result/
```

### Upload AMI to AWS

```bash
# Extract the AMI image
cd result/

# Upload to S3 and register as AMI
aws s3 cp nixos.vhd s3://your-ami-bucket/matrix-$(date +%Y%m%d).vhd

# Import as AMI
aws ec2 import-image \
  --description "Matrix Server NixOS $(date +%Y%m%d)" \
  --disk-containers \
    "Description=Matrix NixOS,Format=VHD,UserBucket={S3Bucket=your-ami-bucket,S3Key=matrix-$(date +%Y%m%d).vhd}"

# Get import task ID and wait for completion
aws ec2 describe-import-image-tasks
```

---

## 4. AWS Infrastructure Setup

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

## 5. Secrets Management with SOPS and Ledger

Create encrypted secrets using your Ledger GPG key:

### Create Secret Files

```bash
# Set up GPG environment (already in your .zshrc)
export GNUPGHOME=~/.gnupg-ledger

# Create the secrets directory structure
mkdir -p nix/secrets/matrix

# Create registration secret file
cat > nix/secrets/matrix-registration.yaml << EOF
registration_shared_secret: "$(openssl rand -base64 48)"
EOF

# Create TURN secret file
TURN_SECRET=$(openssl rand -base64 48)
cat > nix/secrets/matrix-turn.yaml << EOF
turn_shared_secret: "$TURN_SECRET"
EOF

# Create coturn secret file (same as TURN)
echo "$TURN_SECRET" > nix/secrets/turn-secret

# Encrypt with SOPS (Ledger must be connected)
sops -e -i nix/secrets/matrix-registration.yaml
sops -e -i nix/secrets/matrix-turn.yaml
sops -e -i nix/secrets/turn-secret
```

### Update SOPS Configuration

Ensure your `.sops.yaml` includes the Matrix secrets:

```yaml
creation_rules:
  - path_regex: nix/secrets/matrix-.*\.yaml$
    pgp: D2A7EC63E350CC488197CB2ED369B07E00FB233E
  - path_regex: nix/secrets/turn-.*
    pgp: D2A7EC63E350CC488197CB2ED369B07E00FB233E
```

### Update Matrix Profile for SOPS

Modify the sops.secrets section in `nix/profiles/matrix-server.nix`:

```nix
sops.secrets = {
  "matrix-registration" = {
    sopsFile = ../../secrets/matrix-registration.yaml;
    format = "yaml";
    owner = "matrix-synapse";
    group = "matrix-synapse";
    mode = "0400";
  };
  "matrix-turn" = {
    sopsFile = ../../secrets/matrix-turn.yaml;
    format = "yaml";
    owner = "matrix-synapse";
    group = "matrix-synapse";
    mode = "0400";
  };
  "turn-secret" = {
    sopsFile = ../../secrets/turn-secret;
    format = "binary";
    owner = "turnserver";
    group = "turnserver";
    mode = "0400";
  };
};
```

---

## 6. Deploy & Bootstrap

### Launch EC2 Instance

```bash
# Launch instance from your custom AMI
aws ec2 run-instances \
  --image-id ami-YOUR-MATRIX-AMI \
  --instance-type t3.medium \
  --key-name your-key \
  --security-group-ids sg-matrix \
  --subnet-id subnet-xxx \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=matrix-prod}]'

# Attach Elastic IP
aws ec2 associate-address \
  --instance-id i-xxx \
  --allocation-id eipalloc-xxx
```

### Initial System Check

```bash
# SSH into the instance
ssh admin@your-matrix-server.com

# Check all services are running
systemctl status matrix-synapse nginx coturn postgresql

# View logs if needed
journalctl -u matrix-synapse -f
```

### Create Admin User

```bash
# Use the registration shared secret to create an admin
sudo -u matrix-synapse \
  register_new_matrix_user \
  -c /etc/matrix-synapse/homeserver.yaml \
  -u admin \
  -a  # admin flag
```

### Test Federation

Open the [Matrix Federation Tester](https://federationtester.matrix.org/) and enter your `server_name` (e.g., `example.com`). You should see green checks for `.well-known` delegation and TLS.

---

## 7. Production Notes & Best Practices

### Architecture Decisions

* **PostgreSQL with peer auth**: Uses local socket authentication - the `matrix-synapse` system user connects directly without passwords
* **Well-known delegation**: Federation traffic comes through port 443 via nginx, no need to expose port 8448
* **SOPS with Ledger GPG**: All secrets are encrypted with your hardware wallet key, never exposed in the Nix store

### Common Issues & Solutions

* **YAML config merging**: Keep related config keys in the same file when using `extraConfigFiles`
* **TURN connectivity**: Ensure UDP ports 49152-65535 are open in both NixOS firewall and AWS security group
* **Ledger timeout**: When encrypting with SOPS, confirm on device within 10 seconds

### Optional Enhancements

```nix
# Add Element Web client
services.nginx.virtualHosts."${synapseHost}".locations."/element/" = {
  alias = "${pkgs.element-web}/";
};

# Enable Synapse workers for scale
services.matrix-synapse.workers = {
  enable = true;
  config = { ... };
};

# Add monitoring
services.prometheus.exporters.matrix-synapse.enable = true;
```

---

## 8. Quick Start Checklist

### Pre-deployment
- [ ] Create Matrix profile at `nix/profiles/matrix-server.nix`
- [ ] Update `hosts/ec2-instance.nix` to import Matrix profile
- [ ] Generate and encrypt secrets with SOPS (Ledger connected)
- [ ] Build EC2 AMI: `nix build .#packages.x86_64-linux.ec2-image`
- [ ] Upload AMI to AWS and register

### AWS Infrastructure
- [ ] Create/update security group with Matrix ports
- [ ] Allocate Elastic IP
- [ ] Configure Route 53 DNS records for all domains
- [ ] Launch EC2 instance from custom AMI
- [ ] Associate Elastic IP to instance

### Post-deployment
- [ ] SSH to instance and verify all services running
- [ ] Create initial admin user
- [ ] Test federation at [federationtester.matrix.org](https://federationtester.matrix.org/)
- [ ] Configure Element Web or other clients
- [ ] Set up monitoring and backups

## 9. Integration with Existing Infrastructure

This Matrix deployment integrates seamlessly with your existing Nix configuration:

- **Modular profiles**: Matrix server is just another profile like `developer` or `cloud-cli`
- **EC2 images**: Built using your existing `nixos-generators` setup
- **Secrets management**: Uses your Ledger-based SOPS workflow
- **Linux builder**: macOS users can cross-compile via the declarative builder VM
- **Infrastructure as Code**: Can be managed via your Terranix modules if desired

For Terraform integration, add the Matrix infrastructure to `nix/infra/aws.nix` to manage everything declaratively.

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
