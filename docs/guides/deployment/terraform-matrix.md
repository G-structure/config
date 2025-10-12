---
title: Matrix Server Deployment with Terraform and NixOS
description: Complete guide to deploying a production Matrix homeserver on AWS EC2 using Terranix and baked AMIs
---

# Matrix Server Deployment with Terraform and NixOS

This guide documents the **recommended production deployment approach** for running a Matrix homeserver (Synapse) on AWS EC2 using:

- **Terranix** - Generate Terraform JSON from Nix modules
- **Baked AMIs** - Pre-built NixOS images with nixos-generators
- **SOPS + Age** - Secrets management for remote deployments
- **Immutable infrastructure** - Version-controlled, reproducible deployments

---

## Table of Contents

1. [Overview](#overview)
2. [Architecture](#architecture)
3. [Prerequisites](#prerequisites)
4. [Phase 1: AMI Building](#phase-1-ami-building)
5. [Phase 2: Terranix Infrastructure](#phase-2-terranix-infrastructure)
6. [Phase 3: Deployment Automation](#phase-3-deployment-automation)
7. [Phase 4: Secrets Management](#phase-4-secrets-management)
8. [Operations and Maintenance](#operations-and-maintenance)
9. [Troubleshooting](#troubleshooting)
10. [Advanced Topics](#advanced-topics)

---

## Overview

### What This Approach Provides

✅ **Infrastructure as Code** - All AWS resources defined in Nix/Terraform
✅ **Immutable Deployments** - AMI changes are versioned and auditable
✅ **Declarative Configuration** - NixOS handles all service configuration
✅ **Secret Management** - SOPS encryption with age keys for remote access
✅ **Disaster Recovery** - Recreate entire stack from Git repository
✅ **Cost Effective** - Single t3.medium instance handles small-to-medium communities

### Why Terranix + Baked AMI?

**Terranix advantages:**
- Leverage NixOS module system for infrastructure code
- Compose infrastructure from reusable modules
- Type-safe configuration with Nix
- Already integrated into your existing Nix configuration

**Baked AMI advantages:**
- Immutable infrastructure principle
- Faster boot times (no configuration on first boot)
- Version control for entire system state
- Rollback capability (previous AMI versions)
- No dependency on external repos during boot

**Alternative approaches and why we don't use them:**

| Approach | Why Not? |
|----------|----------|
| **Plain HCL Terraform** | Loses NixOS module system composition benefits |
| **terraform-nixos modules** | Too opinionated, adds complexity for single-server deployments |
| **NixOps** | Less flexible, poor multi-provider support, abandoned by some |
| **Manual Console** | Not reproducible, no disaster recovery, error-prone |

---

## Architecture

### Separation of Concerns

```
┌─────────────────────────────────────────────────────────────────┐
│                     LOCAL DEVELOPMENT                           │
├─────────────────────────────────────────────────────────────────┤
│                                                                 │
│  ┌──────────────────────┐        ┌──────────────────────┐      │
│  │  NixOS Configuration │        │  Terranix Modules    │      │
│  │  (nix/profiles/)     │        │  (nix/infra/)        │      │
│  │                      │        │                      │      │
│  │  • Synapse settings  │        │  • VPC/Networking    │      │
│  │  • PostgreSQL config │        │  • Security groups   │      │
│  │  • Nginx reverse proxy│       │  • IAM roles         │      │
│  │  • Coturn TURN server│        │  • Elastic IPs       │      │
│  │  • SOPS secrets      │        │  • Route 53 DNS      │      │
│  └──────────┬───────────┘        └──────────┬───────────┘      │
│             │                               │                  │
│             ▼                               ▼                  │
│  ┌──────────────────────┐        ┌──────────────────────┐      │
│  │  nixos-generators    │        │  terranix build      │      │
│  │  (Build AMI)         │        │  (Generate TF JSON)  │      │
│  └──────────┬───────────┘        └──────────┬───────────┘      │
│             │                               │                  │
└─────────────┼───────────────────────────────┼──────────────────┘
              │                               │
              ▼                               ▼
┌─────────────────────────────────────────────────────────────────┐
│                        AWS CLOUD                                │
├─────────────────────────────────────────────────────────────────┤
│                                                                 │
│  ┌──────────────────────┐        ┌──────────────────────┐      │
│  │   S3 Bucket          │        │  Terraform State     │      │
│  │   (AMI Storage)      │        │  (S3 Backend)        │      │
│  │                      │        │                      │      │
│  │  matrix-2025-01.vhd  │◄───────┤  terraform.tfstate   │      │
│  │  matrix-2025-02.vhd  │        │                      │      │
│  └──────────┬───────────┘        └──────────────────────┘      │
│             │                                                   │
│             ▼                                                   │
│  ┌──────────────────────┐                                       │
│  │   AMI Registry       │                                       │
│  │   ami-xxxxx (latest) │                                       │
│  └──────────┬───────────┘                                       │
│             │                                                   │
│             ▼                                                   │
│  ┌──────────────────────────────────────────────┐              │
│  │          EC2 Instance (t3.medium)            │              │
│  │  ┌──────────────────────────────────────┐   │              │
│  │  │  Pre-baked NixOS System              │   │              │
│  │  │  • Synapse (configured)              │   │              │
│  │  │  • PostgreSQL (initialized)          │   │              │
│  │  │  • Nginx (with ACME)                 │   │              │
│  │  │  • Coturn (configured)               │   │              │
│  │  │  • SOPS age key (deployed at boot)   │   │              │
│  │  └──────────────────────────────────────┘   │              │
│  │                                              │              │
│  │  Elastic IP: 52.10.20.30 ────────────►  │              │
│  └──────────────────────────────────────────────┘              │
│                           │                                     │
│                           ▼                                     │
│  ┌──────────────────────────────────────────────┐              │
│  │          Route 53 DNS Records                │              │
│  │  • matrix.example.com    → 52.10.20.30      │              │
│  │  • turn.example.com      → 52.10.20.30      │              │
│  │  • example.com           → 52.10.20.30      │              │
│  └──────────────────────────────────────────────┘              │
│                                                                 │
└─────────────────────────────────────────────────────────────────┘
```

### Deployment Workflow

```
┌──────────────────────────────────────────────────────────────┐
│                 DEPLOYMENT LIFECYCLE                         │
├──────────────────────────────────────────────────────────────┤
│                                                              │
│  1. Development                                              │
│     • Edit nix/profiles/matrix-server.nix                   │
│     • Update Synapse/PostgreSQL/nginx settings              │
│     • Test locally (optional)                               │
│                                                              │
│  2. Build AMI (Local, using Linux Builder)                  │
│     nix build .#ec2-matrix-image                            │
│     • Cross-compile on macOS → x86_64-linux                │
│     • Generate VHD disk image                               │
│     • Output: result/nixos.vhd                              │
│                                                              │
│  3. Upload to S3                                            │
│     aws s3 cp result/nixos.vhd s3://matrix-amis/...         │
│     • Multi-part upload for large files                     │
│     • Versioned by timestamp                                │
│                                                              │
│  4. Import AMI                                              │
│     aws ec2 import-image --disk-containers ...              │
│     • AWS converts VHD → AMI                                │
│     • Wait for import completion (~15 minutes)              │
│     • Result: ami-xxxxxxxxxxxxx                             │
│                                                              │
│  5. Generate Terraform                                      │
│     nix build .#tf-matrix                                   │
│     • Terranix processes nix/infra/matrix.nix               │
│     • Output: result/config.tf.json                         │
│                                                              │
│  6. Apply Infrastructure                                    │
│     cd result && terraform init && terraform apply          │
│     • Create/update VPC, subnets, security groups          │
│     • Launch EC2 instance with new AMI                      │
│     • Associate Elastic IP                                  │
│     • Create Route 53 DNS records                           │
│                                                              │
│  7. Bootstrap (First Deployment Only)                       │
│     ssh admin@matrix.example.com                            │
│     • Deploy age key for SOPS                               │
│     • Verify services started correctly                     │
│     • Create Matrix admin user                              │
│                                                              │
└──────────────────────────────────────────────────────────────┘
```

### What Gets Managed Where

| Component | Managed By | Why |
|-----------|------------|-----|
| **VPC, Subnets, IGW** | Terraform | Cloud infrastructure primitives |
| **Security Groups** | Terraform | Network access control |
| **Elastic IP** | Terraform | Stable public IP for DNS |
| **Elastic IP Association** | Terraform | Declarative EIP binding (no user_data) |
| **Route 53 DNS** | Terraform | Automated DNS management |
| **IAM Roles/Policies** | Terraform | AWS permissions (CloudWatch only) |
| **EC2 Instance** | Terraform | Launch and lifecycle |
| **AMI** | Nix (nixos-generators) | OS image building |
| **Synapse Config** | NixOS | Application configuration |
| **PostgreSQL** | NixOS | Database configuration |
| **Nginx** | NixOS | Reverse proxy configuration |
| **Coturn** | NixOS | TURN server configuration |
| **Secrets** | SOPS + Age | Encrypted at rest, decrypted at runtime |

---

## Prerequisites

### Repository Structure

This guide assumes you have the following files in your Nix configuration:

```
Config/
├── flake.nix                           # Main flake with package outputs
├── nix/
│   ├── modules/
│   │   ├── common.nix                  # Cross-platform common config
│   │   ├── linux-base.nix              # Linux-specific base config
│   │   ├── cloud/
│   │   │   └── ec2-base.nix           # EC2-specific configuration
│   │   └── secrets/
│   │       └── sops.nix                # SOPS secrets management
│   ├── profiles/
│   │   └── matrix-server.nix           # Matrix homeserver profile
│   └── infra/
│       ├── aws.nix                     # Base AWS Terranix config
│       └── matrix.nix                  # Matrix-specific infrastructure
├── hosts/
│   └── ec2-matrix.nix                  # EC2 Matrix host configuration
└── docs/
    └── guides/deployment/
        └── terraform-matrix.md         # This guide
```

**Key files to review:**
- `nix/modules/cloud/ec2-base.nix` - EC2 optimizations (already in repo)
- `nix/infra/aws.nix` - Base AWS infrastructure (already in repo)

### Required Tools

```bash
# On your macOS laptop
nix --version              # Nix with flakes enabled
darwin-rebuild --version   # nix-darwin
aws --version             # AWS CLI v2
terraform --version       # Terraform >= 1.10.0 (for S3 native locking)
```

**Note:** Terraform 1.10.0+ is required for native S3 state locking (`use_lockfile = true`). If you have an older version, upgrade with:

```bash
# macOS
brew upgrade terraform

# Or via Nix
nix profile install nixpkgs#terraform
```

### AWS Account Setup

1. **AWS Account with appropriate permissions:**
   - EC2 (full access)
   - VPC (full access)
   - S3 (read/write)
   - Route 53 (read/write)
   - IAM (create roles and policies)

2. **AWS CLI configured:**
   ```bash
   aws configure
   # Enter your Access Key ID and Secret Access Key
   ```

3. **S3 Bucket for Terraform state:**
   ```bash
   # Create state bucket
   aws s3api create-bucket \
     --bucket wikigen-terraform-state \
     --region us-west-2 \
     --create-bucket-configuration LocationConstraint=us-west-2

   # Enable versioning (for state history and recovery)
   aws s3api put-bucket-versioning \
     --bucket wikigen-terraform-state \
     --versioning-configuration Status=Enabled

   # Enable encryption at rest
   aws s3api put-bucket-encryption \
     --bucket wikigen-terraform-state \
     --server-side-encryption-configuration '{
       "Rules": [{
         "ApplyServerSideEncryptionByDefault": {
           "SSEAlgorithm": "AES256"
         }
       }]
     }'

   # Block public access (security best practice)
   aws s3api put-public-access-block \
     --bucket wikigen-terraform-state \
     --public-access-block-configuration \
       BlockPublicAcls=true,\
IgnorePublicAcls=true,\
BlockPublicPolicy=true,\
RestrictPublicBuckets=true
   ```

   **Note:** No DynamoDB table needed! Terraform 1.10+ uses native S3 locking via `use_lockfile = true`.

4. **S3 Bucket for AMI storage:**
   ```bash
   aws s3api create-bucket \
     --bucket matrix-amis-$(aws sts get-caller-identity --query Account --output text) \
     --region us-west-2 \
     --create-bucket-configuration LocationConstraint=us-west-2
   ```

5. **Route 53 Hosted Zone:**
   ```bash
   # If you don't have one already
   aws route53 create-hosted-zone \
     --name example.com \
     --caller-reference $(date +%s)

   # Note the Zone ID from output
   ```

### Domain Configuration

**Before starting, you need:**
- A domain name (e.g., `example.com`)
- Route 53 hosted zone created
- Name servers configured at your registrar pointing to AWS

**Test DNS delegation:**
```bash
dig +short NS example.com
# Should return AWS name servers like:
# ns-123.awsdns-12.com
# ns-456.awsdns-45.net
```

### Linux Builder (macOS Only)

Ensure your Linux builder is working:

```bash
# Test SSH to builder
ssh -p 31022 -i /etc/nix/builder_ed25519 builder@localhost

# Check builder logs
tail -f ~/Library/Logs/nix-linux-builder/stderr-aarch64.log

# If broken, rebuild darwin config
darwin-rebuild switch --flake .#wikigen-mac
```

See `docs/guides/builder.md` for troubleshooting.

---

## Phase 1: AMI Building

### Step 1: Update Matrix Profile

Ensure `nix/profiles/matrix-server.nix` is configured for remote deployment with age keys:

```nix
# nix/profiles/matrix-server.nix
{ config, lib, pkgs, ... }:

let
  domain      = "example.com";
  synapseHost = "matrix.${domain}";
  turnHost    = "turn.${domain}";
  acmeEmail   = "admin@${domain}";
  baseUrl     = "https://${synapseHost}";

  wellKnownClient = builtins.toJSON {
    "m.homeserver".base_url = baseUrl;
  };
  wellKnownServer = builtins.toJSON {
    "m.server" = "${synapseHost}:443";
  };
in
{
  # Use age key for SOPS (not Ledger GPG)
  sops.age.keyFile = "/etc/sops/age-keys.txt";

  # Disable GPG (not available on remote)
  sops.gnupg.sshKeyPaths = [];

  # TLS / ACME
  security.acme = {
    acceptTerms = true;
    defaults.email = acmeEmail;
  };

  # PostgreSQL
  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_16;
    ensureDatabases = [ "matrix-synapse" ];
    ensureUsers = [{
      name = "matrix-synapse";
      ensureDBOwnership = true;
    }];
  };

  # Matrix Synapse
  services.matrix-synapse = {
    enable = true;

    settings = {
      server_name = domain;
      public_baseurl = baseUrl;

      listeners = [{
        port = 8008;
        bind_addresses = [ "127.0.0.1" "::1" ];
        type = "http";
        tls = false;
        x_forwarded = true;
        resources = [{ names = [ "client" "federation" ]; compress = true; }];
      }];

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

      turn_uris = [
        "turn:${turnHost}:3478?transport=udp"
        "turns:${turnHost}:5349?transport=udp"
        "turns:${turnHost}:5349?transport=tcp"
      ];
    };

    extraConfigFiles = [
      config.sops.secrets."matrix/registration".path
      config.sops.secrets."matrix/turn".path
    ];
  };

  # Nginx reverse proxy
  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;

    virtualHosts = {
      "${synapseHost}" = {
        enableACME = true;
        forceSSL = true;
        locations."/_matrix/".proxyPass = "http://[::1]:8008";
        locations."/_synapse/".proxyPass = "http://[::1]:8008";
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

  # Coturn TURN server
  services.coturn = {
    enable = true;
    realm = turnHost;
    listening-port = 3478;
    tls-listening-port = 5349;
    use-auth-secret = true;
    static-auth-secret-file = config.sops.secrets."turn/secret".path;
    min-port = 49152;
    max-port = 65535;
    cert = "${config.security.acme.certs.${turnHost}.directory}/fullchain.pem";
    pkey = "${config.security.acme.certs.${turnHost}.directory}/key.pem";
    no-tcp-relay = false;
    secure-stun = true;
  };

  # Secrets
  sops.secrets = {
    "matrix/registration" = {
      sopsFile = ../../secrets/matrix-registration.yaml;
      format = "yaml";
      owner = "matrix-synapse";
      group = "matrix-synapse";
      mode = "0400";
    };
    "matrix/turn" = {
      sopsFile = ../../secrets/matrix-turn.yaml;
      format = "yaml";
      owner = "matrix-synapse";
      group = "matrix-synapse";
      mode = "0400";
    };
    "turn/secret" = {
      sopsFile = ../../secrets/turn-secret;
      format = "binary";
      owner = "turnserver";
      group = "turnserver";
      mode = "0400";
    };
  };

  # Firewall
  networking.firewall = {
    enable = true;
    allowedTCPPorts = [ 80 443 5349 ];
    allowedUDPPorts = [ 3478 5349 ];
    allowedUDPPortRanges = [{ from = 49152; to = 65535; }];
  };

  # System packages
  environment.systemPackages = with pkgs; [
    vim
    htop
    curl
    wget
    git
    jq
  ];

  # Enable SSH
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  # Admin user
  users.users.admin = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      # Add your SSH public key here
      "ssh-ed25519 AAAA... your-key@laptop"
    ];
  };

  # Allow sudo without password (for remote deployments)
  security.sudo.wheelNeedsPassword = false;

  system.stateVersion = "24.11";
}
```

### Step 2: Create EC2 Host Configuration

Create `hosts/ec2-matrix.nix`:

```nix
# hosts/ec2-matrix.nix
{ config, pkgs, lib, ... }:

{
  imports = [
    ../nix/modules/cloud/ec2-base.nix      # EC2-specific base config
    ../nix/modules/common.nix              # Cross-platform common config
    ../nix/modules/linux-base.nix          # Linux-specific base config
    ../nix/profiles/matrix-server.nix      # Matrix homeserver profile
    ../nix/modules/secrets/sops.nix        # SOPS secrets management
  ];

  # Set primary user for SOPS home directory resolution
  system.primaryUser = "admin";

  # Override EC2 base hostname
  networking.hostName = "matrix-prod";

  # Amazon image size (for nixos-generators)
  amazonImage.sizeMB = lib.mkDefault 16384;  # 16 GB root volume

  # Admin user configuration
  users.users.admin = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      # Add your SSH public key here
      "ssh-ed25519 AAAA... your-key@laptop"
    ];
  };

  system.stateVersion = "24.11";
}
```

**Note:** The `ec2-base.nix` module provides:
- ✅ EC2-optimized boot settings (console output, partition growing)
- ✅ systemd-networkd for cloud networking
- ✅ Cloud-init for EC2 metadata
- ✅ AWS SSM Agent for Session Manager access
- ✅ Secure SSH (no password auth)
- ✅ Essential cloud packages (awscli2, htop, vim, etc.)
- ✅ Automatic garbage collection (weekly)
- ✅ Minimal documentation (saves disk space)
```

### Step 3: Add Package Output to Flake

Edit `flake.nix` to add EC2 Matrix image builder:

```nix
# flake.nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixos-generators = {
      url = "github:nix-community/nixos-generators";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # ... other inputs ...
  };

  outputs = { self, nixpkgs, nixos-generators, ... }@inputs:
  let
    # ... existing config ...
  in
  {
    # ... existing outputs ...

    # NixOS configurations
    nixosConfigurations = {
      ec2-matrix = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/ec2-matrix.nix
        ];
      };
    };

    # Per-system packages
    perSystem = { system, pkgs, ... }: {
      packages = {
        # ... existing packages ...

        # EC2 Matrix AMI (x86_64)
        ec2-matrix-image = nixos-generators.nixosGenerate {
          system = "x86_64-linux";
          format = "amazon";
          modules = [
            ./hosts/ec2-matrix.nix
          ];
        };

        # EC2 Matrix AMI (ARM - Graviton)
        ec2-matrix-image-arm = nixos-generators.nixosGenerate {
          system = "aarch64-linux";
          format = "amazon";
          modules = [
            ./hosts/ec2-matrix.nix
          ];
        };
      };
    };
  };
}
```

### Step 4: Build the AMI

```bash
# Build x86_64 AMI (uses Linux builder on macOS)
nix build .#packages.x86_64-linux.ec2-matrix-image

# Check output
ls -lh result/
# Should see nixos.vhd

# Get file size (for S3 upload planning)
du -sh result/nixos.vhd
```

**Build time:** ~10-30 minutes depending on:
- Your Linux builder performance
- Whether Nix cache has packages
- Network speed for package downloads

**Common issues:**
- **Builder connection fails**: Check `~/Library/Logs/nix-linux-builder/stderr-aarch64.log`
- **Out of disk space**: Builder VM default is 20GB, may need adjustment
- **Build errors**: Check that all imports in `hosts/ec2-matrix.nix` are valid

---

## Phase 2: Terranix Infrastructure

### Step 1: Create Terranix Matrix Module

Create `nix/infra/matrix.nix`:

```nix
# nix/infra/matrix.nix
{ lib, ... }:

{
  # Import base AWS infrastructure
  imports = [ ./aws.nix ];

  # Terraform configuration
  terraform = {
    required_version = ">= 1.10.0";
    required_providers = {
      aws = {
        source = "hashicorp/aws";
        version = "~> 5.0";
      };
    };

    backend.s3 = {
      bucket = "wikigen-terraform-state";
      key = "matrix/terraform.tfstate";
      region = "us-west-2";
      encrypt = true;
      # Use native S3 locking (Terraform 1.10+) instead of DynamoDB
      use_lockfile = true;
    };
  };

  # Provider configuration
  provider.aws = {
    region = "us-west-2";
    default_tags = {
      tags = {
        Environment = "production";
        ManagedBy = "terraform";
        Service = "matrix";
        Owner = "wikigen";
      };
    };
  };

  # Variables
  variable = {
    matrix_ami_id = {
      type = "string";
      description = "AMI ID for Matrix server (built with nixos-generators)";
    };

    domain = {
      type = "string";
      default = "example.com";
      description = "Base domain for Matrix server";
    };

    route53_zone_id = {
      type = "string";
      description = "Route 53 hosted zone ID for domain";
    };

    instance_type = {
      type = "string";
      default = "t3.medium";
      description = "EC2 instance type (2 vCPU, 4 GB RAM)";
    };

    ssh_public_key = {
      type = "string";
      description = "SSH public key for admin access";
    };

    enable_monitoring = {
      type = "bool";
      default = false;
      description = "Enable detailed CloudWatch monitoring";
    };
  };

  # Data sources
  data.aws_caller_identity.current = {};

  # S3 bucket for AMI storage
  resource.aws_s3_bucket.matrix_amis = {
    bucket = "matrix-amis-\${data.aws_caller_identity.current.account_id}";

    tags = {
      Name = "Matrix AMI Storage";
      Purpose = "Store VHD files for EC2 import";
    };
  };

  resource.aws_s3_bucket_versioning.matrix_amis = {
    bucket = "\${aws_s3_bucket.matrix_amis.id}";
    versioning_configuration = {
      status = "Enabled";
    };
  };

  resource.aws_s3_bucket_lifecycle_configuration.matrix_amis = {
    bucket = "\${aws_s3_bucket.matrix_amis.id}";

    rule = [
      {
        id = "delete-old-vhds";
        status = "Enabled";
        expiration = {
          days = 90;
        };
        filter = {
          prefix = "matrix-";
        };
      }
    ];
  };

  # Security Group for Matrix
  resource.aws_security_group.matrix = {
    name = "matrix-homeserver";
    description = "Security group for Matrix Synapse + TURN server";
    vpc_id = "\${aws_vpc.main.id}";

    tags = {
      Name = "matrix-homeserver-sg";
    };
  };

  # Matrix HTTP/HTTPS
  resource.aws_vpc_security_group_ingress_rule.matrix_http = {
    security_group_id = "\${aws_security_group.matrix.id}";
    cidr_ipv4 = "0.0.0.0/0";
    from_port = 80;
    to_port = 80;
    ip_protocol = "tcp";
    description = "HTTP for ACME challenges";
  };

  resource.aws_vpc_security_group_ingress_rule.matrix_https = {
    security_group_id = "\${aws_security_group.matrix.id}";
    cidr_ipv4 = "0.0.0.0/0";
    from_port = 443;
    to_port = 443;
    ip_protocol = "tcp";
    description = "HTTPS for Matrix client/federation";
  };

  # TURN server UDP
  resource.aws_vpc_security_group_ingress_rule.turn_udp = {
    security_group_id = "\${aws_security_group.matrix.id}";
    cidr_ipv4 = "0.0.0.0/0";
    from_port = 3478;
    to_port = 3478;
    ip_protocol = "udp";
    description = "TURN server UDP";
  };

  # TURN server TLS (TCP)
  resource.aws_vpc_security_group_ingress_rule.turn_tls_tcp = {
    security_group_id = "\${aws_security_group.matrix.id}";
    cidr_ipv4 = "0.0.0.0/0";
    from_port = 5349;
    to_port = 5349;
    ip_protocol = "tcp";
    description = "TURN server TLS over TCP";
  };

  # TURN server TLS (UDP)
  resource.aws_vpc_security_group_ingress_rule.turn_tls_udp = {
    security_group_id = "\${aws_security_group.matrix.id}";
    cidr_ipv4 = "0.0.0.0/0";
    from_port = 5349;
    to_port = 5349;
    ip_protocol = "udp";
    description = "TURN server TLS over UDP";
  };

  # TURN relay ports (ephemeral UDP range)
  resource.aws_vpc_security_group_ingress_rule.turn_relay = {
    security_group_id = "\${aws_security_group.matrix.id}";
    cidr_ipv4 = "0.0.0.0/0";
    from_port = 49152;
    to_port = 65535;
    ip_protocol = "udp";
    description = "TURN relay ephemeral ports";
  };

  # SSH access
  resource.aws_vpc_security_group_ingress_rule.matrix_ssh = {
    security_group_id = "\${aws_security_group.matrix.id}";
    cidr_ipv4 = "0.0.0.0/0";
    from_port = 22;
    to_port = 22;
    ip_protocol = "tcp";
    description = "SSH administrative access";
  };

  # Egress (allow all outbound)
  resource.aws_vpc_security_group_egress_rule.matrix_all = {
    security_group_id = "\${aws_security_group.matrix.id}";
    cidr_ipv4 = "0.0.0.0/0";
    ip_protocol = "-1";
    description = "Allow all outbound traffic";
  };

  # Elastic IP (stable public IP for DNS)
  resource.aws_eip.matrix = {
    domain = "vpc";

    tags = {
      Name = "matrix-homeserver-eip";
      Service = "matrix";
    };
  };

  # IAM Role for Matrix instance (optional, for CloudWatch Logs)
  resource.aws_iam_role.matrix = {
    name = "matrix-homeserver-role";

    assume_role_policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [{
        Effect = "Allow";
        Principal = {
          Service = "ec2.amazonaws.com";
        };
        Action = "sts:AssumeRole";
      }];
    };

    tags = {
      Name = "matrix-homeserver-role";
    };
  };

  # Policy: CloudWatch Agent (metrics + logs)
  resource.aws_iam_role_policy_attachment.matrix_cloudwatch = {
    role = "\${aws_iam_role.matrix.name}";
    policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy";
  };

  # Policy: SSM Agent (for Session Manager access)
  resource.aws_iam_role_policy_attachment.matrix_ssm = {
    role = "\${aws_iam_role.matrix.name}";
    policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore";
  };

  # Instance Profile
  resource.aws_iam_instance_profile.matrix = {
    name = "matrix-homeserver-profile";
    role = "\${aws_iam_role.matrix.name}";
  };

  # SSH Key Pair
  resource.aws_key_pair.matrix = {
    key_name = "matrix-admin-key";
    public_key = "\${var.ssh_public_key}";

    tags = {
      Name = "matrix-admin-key";
    };
  };

  # EC2 Instance
  resource.aws_instance.matrix = {
    ami = "\${var.matrix_ami_id}";
    instance_type = "\${var.instance_type}";
    subnet_id = "\${aws_subnet.public[0].id}";
    vpc_security_group_ids = [ "\${aws_security_group.matrix.id}" ];
    iam_instance_profile = "\${aws_iam_instance_profile.matrix.name}";
    key_name = "\${aws_key_pair.matrix.key_name}";

    monitoring = "\${var.enable_monitoring}";

    root_block_device = {
      volume_size = 50;  # 50 GB for Matrix + PostgreSQL
      volume_type = "gp3";
      iops = 3000;
      throughput = 125;
      encrypted = true;
      delete_on_termination = true;
    };

    tags = {
      Name = "matrix-homeserver";
      Service = "matrix";
    };

    # Prevent accidental termination
    disable_api_termination = false;

    # Lifecycle: Create before destroying (for updates)
    lifecycle = {
      create_before_destroy = true;
    };
  };

  # Associate Elastic IP to instance
  # Terraform manages this association - no user_data script needed
  resource.aws_eip_association.matrix = {
    allocation_id = "\${aws_eip.matrix.id}";
    instance_id = "\${aws_instance.matrix.id}";
  };

  # Route 53 DNS Records

  # Apex domain (example.com)
  resource.aws_route53_record.matrix_apex = {
    zone_id = "\${var.route53_zone_id}";
    name = "\${var.domain}";
    type = "A";
    ttl = 300;
    records = [ "\${aws_eip.matrix.public_ip}" ];
  };

  # Matrix subdomain (matrix.example.com)
  resource.aws_route53_record.matrix_synapse = {
    zone_id = "\${var.route53_zone_id}";
    name = "matrix.\${var.domain}";
    type = "A";
    ttl = 300;
    records = [ "\${aws_eip.matrix.public_ip}" ];
  };

  # TURN subdomain (turn.example.com)
  resource.aws_route53_record.matrix_turn = {
    zone_id = "\${var.route53_zone_id}";
    name = "turn.\${var.domain}";
    type = "A";
    ttl = 300;
    records = [ "\${aws_eip.matrix.public_ip}" ];
  };

  # Outputs
  output = {
    matrix_public_ip = {
      value = "\${aws_eip.matrix.public_ip}";
      description = "Matrix server public IP address";
    };

    matrix_instance_id = {
      value = "\${aws_instance.matrix.id}";
      description = "Matrix EC2 instance ID";
    };

    matrix_dns = {
      value = "matrix.\${var.domain}";
      description = "Matrix server DNS hostname";
    };

    matrix_ami_bucket = {
      value = "\${aws_s3_bucket.matrix_amis.bucket}";
      description = "S3 bucket for AMI storage";
    };

    ssh_command = {
      value = "ssh -i ~/.ssh/id_ed25519 admin@\${aws_eip.matrix.public_ip}";
      description = "SSH command to connect to Matrix server";
    };
  };
}
```

### Step 2: Add Terraform Package Output

Update `flake.nix`:

```nix
# flake.nix
{
  outputs = { self, nixpkgs, ... }@inputs:
  {
    # ... existing outputs ...

    perSystem = { system, pkgs, ... }: {
      packages = {
        # ... existing packages ...

        # Generate Terraform JSON for Matrix infrastructure
        tf-matrix = pkgs.stdenv.mkDerivation {
          name = "terraform-matrix";
          src = ./nix/infra;
          buildInputs = [ pkgs.terranix ];

          buildPhase = ''
            terranix matrix.nix > config.tf.json
          '';

          installPhase = ''
            mkdir -p $out
            cp config.tf.json $out/

            # Create terraform.tfvars template
            cat > $out/terraform.tfvars.example <<EOF
# Matrix Infrastructure Configuration
# Copy to terraform.tfvars and fill in values

matrix_ami_id = "ami-xxxxxxxxxxxxx"  # Replace with your AMI ID
domain = "example.com"               # Your domain name
route53_zone_id = "Z1234567890ABC"   # Route 53 hosted zone ID
instance_type = "t3.medium"          # EC2 instance type
enable_monitoring = false            # Enable detailed monitoring

# SSH public key (get from: cat ~/.ssh/id_ed25519.pub)
ssh_public_key = "ssh-ed25519 AAAA... your-key@laptop"
EOF

            # Create README
            cat > $out/README.md <<'ENDREADME'
# Matrix Infrastructure Terraform

This directory contains generated Terraform configuration for Matrix homeserver.

## Usage

1. Copy terraform.tfvars.example to terraform.tfvars
2. Fill in your AMI ID and other variables
3. Initialize Terraform: terraform init
4. Plan deployment: terraform plan
5. Apply: terraform apply

## Variables

See terraform.tfvars.example for all available variables.

## Outputs

After apply, useful outputs:
- matrix_public_ip: Server IP address
- matrix_dns: DNS hostname
- ssh_command: SSH connection command
ENDREADME
          '';
        };
      };
    };
  };
}
```

### Step 3: Generate Terraform Configuration

```bash
# Generate Terraform JSON
nix build .#tf-matrix

# Inspect output
ls -la result/
# config.tf.json
# terraform.tfvars.example
# README.md

# View generated Terraform
jq . result/config.tf.json | less
```

---

## Phase 3: Deployment Automation

### Step 1: Create Deployment Script

Create `scripts/deploy-matrix.sh`:

```bash
#!/usr/bin/env bash
# scripts/deploy-matrix.sh
# Deploy Matrix homeserver to AWS EC2 using Terranix and baked AMI

set -euo pipefail

# Configuration
REGION="${AWS_REGION:-us-west-2}"
DOMAIN="${MATRIX_DOMAIN:-example.com}"
ROUTE53_ZONE_ID="${ROUTE53_ZONE_ID:-}"
SSH_PUBLIC_KEY="${SSH_PUBLIC_KEY:-$(cat ~/.ssh/id_ed25519.pub)}"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Logging functions
log_info() {
    echo -e "${GREEN}[INFO]${NC} $*"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $*"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $*"
}

# Check prerequisites
check_prerequisites() {
    log_info "Checking prerequisites..."

    if ! command -v nix &> /dev/null; then
        log_error "nix not found. Install Nix first."
        exit 1
    fi

    if ! command -v aws &> /dev/null; then
        log_error "aws CLI not found. Install AWS CLI v2."
        exit 1
    fi

    if ! command -v terraform &> /dev/null; then
        log_error "terraform not found. Install Terraform >= 1.8.0."
        exit 1
    fi

    if ! aws sts get-caller-identity &> /dev/null; then
        log_error "AWS CLI not configured. Run 'aws configure'."
        exit 1
    fi

    if [ -z "$ROUTE53_ZONE_ID" ]; then
        log_error "ROUTE53_ZONE_ID not set. Export it or edit this script."
        exit 1
    fi

    log_info "Prerequisites check passed!"
}

# Build AMI
build_ami() {
    log_info "Building Matrix AMI with nixos-generators..."
    log_warn "This may take 10-30 minutes on first build..."

    nix build .#packages.x86_64-linux.ec2-matrix-image --print-build-logs

    if [ ! -f result/nixos.vhd ]; then
        log_error "AMI build failed: result/nixos.vhd not found"
        exit 1
    fi

    AMI_SIZE=$(du -sh result/nixos.vhd | awk '{print $1}')
    log_info "AMI built successfully! Size: $AMI_SIZE"
}

# Upload to S3
upload_to_s3() {
    log_info "Uploading VHD to S3..."

    ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
    BUCKET="matrix-amis-${ACCOUNT_ID}"
    TIMESTAMP=$(date +%Y%m%d-%H%M%S)
    S3_KEY="matrix-${TIMESTAMP}.vhd"

    # Create bucket if it doesn't exist
    if ! aws s3 ls "s3://${BUCKET}" 2>&1 | grep -q ''; then
        log_info "Creating S3 bucket: $BUCKET"
        aws s3api create-bucket \
            --bucket "$BUCKET" \
            --region "$REGION" \
            --create-bucket-configuration "LocationConstraint=$REGION"

        aws s3api put-bucket-versioning \
            --bucket "$BUCKET" \
            --versioning-configuration Status=Enabled
    fi

    log_info "Uploading to s3://${BUCKET}/${S3_KEY}..."
    aws s3 cp result/nixos.vhd "s3://${BUCKET}/${S3_KEY}" \
        --region "$REGION" \
        --storage-class STANDARD_IA

    log_info "Upload complete!"
}

# Import AMI
import_ami() {
    log_info "Importing AMI to EC2..."

    ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
    BUCKET="matrix-amis-${ACCOUNT_ID}"
    TIMESTAMP=$(date +%Y%m%d-%H%M%S)
    S3_KEY="matrix-${TIMESTAMP}.vhd"
    DESCRIPTION="Matrix NixOS Homeserver - ${TIMESTAMP}"

    # Start import
    IMPORT_TASK=$(aws ec2 import-image \
        --description "$DESCRIPTION" \
        --disk-containers "Description=${DESCRIPTION},Format=VHD,UserBucket={S3Bucket=${BUCKET},S3Key=${S3_KEY}}" \
        --region "$REGION" \
        --output json)

    IMPORT_ID=$(echo "$IMPORT_TASK" | jq -r '.ImportTaskId')
    log_info "Import task started: $IMPORT_ID"

    # Wait for import completion
    log_info "Waiting for AMI import (this can take 15-30 minutes)..."

    while true; do
        STATUS=$(aws ec2 describe-import-image-tasks \
            --import-task-ids "$IMPORT_ID" \
            --region "$REGION" \
            --output json | jq -r '.ImportImageTasks[0].Status')

        PROGRESS=$(aws ec2 describe-import-image-tasks \
            --import-task-ids "$IMPORT_ID" \
            --region "$REGION" \
            --output json | jq -r '.ImportImageTasks[0].Progress // "0"')

        if [ "$STATUS" = "completed" ]; then
            AMI_ID=$(aws ec2 describe-import-image-tasks \
                --import-task-ids "$IMPORT_ID" \
                --region "$REGION" \
                --output json | jq -r '.ImportImageTasks[0].ImageId')
            log_info "AMI import completed! AMI ID: $AMI_ID"
            break
        elif [ "$STATUS" = "deleted" ] || [ "$STATUS" = "cancelled" ]; then
            log_error "Import failed with status: $STATUS"
            exit 1
        else
            echo -ne "\r${YELLOW}[INFO]${NC} Import progress: ${PROGRESS}% (Status: $STATUS)"
            sleep 30
        fi
    done

    # Tag AMI
    aws ec2 create-tags \
        --resources "$AMI_ID" \
        --tags "Key=Name,Value=matrix-nixos-${TIMESTAMP}" \
               "Key=Service,Value=matrix" \
               "Key=ManagedBy,Value=terraform" \
        --region "$REGION"

    log_info "AMI tagged successfully"

    # Export for terraform
    echo "$AMI_ID" > .matrix-ami-id
}

# Generate Terraform
generate_terraform() {
    log_info "Generating Terraform configuration..."

    nix build .#tf-matrix

    # Create terraform directory
    mkdir -p terraform/matrix
    cp result/config.tf.json terraform/matrix/

    # Read AMI ID
    if [ ! -f .matrix-ami-id ]; then
        log_error "AMI ID not found. Run build and import first."
        exit 1
    fi
    AMI_ID=$(cat .matrix-ami-id)

    # Create terraform.tfvars
    cat > terraform/matrix/terraform.tfvars <<EOF
# Generated by deploy-matrix.sh on $(date)

matrix_ami_id = "$AMI_ID"
domain = "$DOMAIN"
route53_zone_id = "$ROUTE53_ZONE_ID"
instance_type = "t3.medium"
enable_monitoring = false

ssh_public_key = "$SSH_PUBLIC_KEY"
EOF

    log_info "Terraform configuration generated in terraform/matrix/"
}

# Apply Terraform
apply_terraform() {
    log_info "Applying Terraform configuration..."

    cd terraform/matrix

    # Initialize
    log_info "Running terraform init..."
    terraform init

    # Plan
    log_info "Running terraform plan..."
    terraform plan -out=tfplan

    # Apply
    log_info "Running terraform apply..."
    terraform apply tfplan

    # Show outputs
    log_info "Deployment complete! Outputs:"
    terraform output

    cd ../..
}

# Bootstrap instance
bootstrap_instance() {
    log_info "Bootstrapping Matrix instance..."

    cd terraform/matrix
    MATRIX_IP=$(terraform output -raw matrix_public_ip)
    cd ../..

    log_info "Matrix server IP: $MATRIX_IP"

    # Wait for SSH
    log_info "Waiting for SSH to be available..."
    until ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=5 "admin@${MATRIX_IP}" true 2>/dev/null; do
        echo -n "."
        sleep 5
    done
    echo ""

    log_info "SSH is available!"

    # Deploy age key (see Phase 4 for age key generation)
    if [ -f .matrix-age-key.txt ]; then
        log_info "Deploying age key for SOPS..."
        scp .matrix-age-key.txt "admin@${MATRIX_IP}:/tmp/age-keys.txt"
        ssh "admin@${MATRIX_IP}" 'sudo mkdir -p /etc/sops && sudo mv /tmp/age-keys.txt /etc/sops/ && sudo chmod 400 /etc/sops/age-keys.txt && sudo chown root:root /etc/sops/age-keys.txt'
        log_info "Age key deployed"
    else
        log_warn "Age key not found at .matrix-age-key.txt"
        log_warn "Generate one with: age-keygen -o .matrix-age-key.txt"
    fi

    # Check services
    log_info "Checking Matrix services..."
    ssh "admin@${MATRIX_IP}" 'sudo systemctl status matrix-synapse nginx postgresql coturn' || true

    log_info "Bootstrap complete!"
    log_info "Connect with: ssh admin@${MATRIX_IP}"

    # Verify DNS and Federation
    log_info "Verifying DNS and federation..."
    sleep 30  # Wait for DNS propagation

    log_info "Checking well-known server delegation..."
    if curl -f -s "https://${DOMAIN}/.well-known/matrix/server" | grep -q "matrix.${DOMAIN}"; then
        log_info "✅ Well-known server delegation working"
    else
        log_warn "❌ Well-known server delegation not working yet (may need more time for DNS)"
    fi

    log_info "Checking Synapse API..."
    if curl -f -s "https://matrix.${DOMAIN}/_matrix/client/versions" > /dev/null; then
        log_info "✅ Synapse API accessible"
    else
        log_warn "❌ Synapse API not accessible (check ACME certificates)"
    fi

    log_info ""
    log_info "Next steps:"
    log_info "1. Test federation: https://federationtester.matrix.org/"
    log_info "2. Create admin user: ssh admin@${MATRIX_IP}"
    log_info "3. Set up monitoring and backups"
}

# Main
main() {
    case "${1:-all}" in
        check)
            check_prerequisites
            ;;
        build)
            check_prerequisites
            build_ami
            ;;
        upload)
            upload_to_s3
            ;;
        import)
            import_ami
            ;;
        terraform)
            generate_terraform
            apply_terraform
            ;;
        bootstrap)
            bootstrap_instance
            ;;
        all)
            check_prerequisites
            build_ami
            upload_to_s3
            import_ami
            generate_terraform
            apply_terraform
            bootstrap_instance
            log_info "🎉 Matrix homeserver deployed successfully!"
            ;;
        *)
            echo "Usage: $0 {check|build|upload|import|terraform|bootstrap|all}"
            echo ""
            echo "Commands:"
            echo "  check      - Check prerequisites"
            echo "  build      - Build AMI with Nix"
            echo "  upload     - Upload VHD to S3"
            echo "  import     - Import AMI to EC2"
            echo "  terraform  - Generate and apply Terraform"
            echo "  bootstrap  - Bootstrap instance (deploy age key, check services)"
            echo "  all        - Run all steps (default)"
            exit 1
            ;;
    esac
}

# Run
main "$@"
```

Make it executable:

```bash
chmod +x scripts/deploy-matrix.sh
```

### Step 2: Set Environment Variables

Create `.envrc` (for use with direnv) or export manually:

```bash
# .envrc
export AWS_REGION="us-west-2"
export MATRIX_DOMAIN="example.com"
export ROUTE53_ZONE_ID="Z1234567890ABC"  # Replace with your zone ID
export SSH_PUBLIC_KEY="$(cat ~/.ssh/id_ed25519.pub)"
```

Or export manually:

```bash
export AWS_REGION="us-west-2"
export MATRIX_DOMAIN="example.com"
export ROUTE53_ZONE_ID="Z1234567890ABC"
```

### Step 3: Run Deployment

```bash
# Full deployment (all steps)
./scripts/deploy-matrix.sh all

# Or step-by-step:
./scripts/deploy-matrix.sh check      # Verify prerequisites
./scripts/deploy-matrix.sh build      # Build AMI
./scripts/deploy-matrix.sh upload     # Upload to S3
./scripts/deploy-matrix.sh import     # Import as AMI
./scripts/deploy-matrix.sh terraform  # Apply infrastructure
./scripts/deploy-matrix.sh bootstrap  # Bootstrap instance
```

**Expected timeline:**
- Build: 10-30 minutes
- Upload: 5-15 minutes (depends on image size and bandwidth)
- Import: 15-30 minutes (AWS processing)
- Terraform apply: 2-5 minutes
- Bootstrap: 1-2 minutes

**Total: ~35-80 minutes for first deployment**

---

## Phase 4: Secrets Management

### Overview

Matrix requires several secrets:
- **Registration shared secret** - For creating users via CLI
- **TURN shared secret** - For voice/video calls
- **Macaroon secret** - For session tokens (auto-generated)
- **Signing key** - For federation (auto-generated)

We use **SOPS + age keys** for remote deployment (see `docs/guides/secrets-management/sops.md` for the "Age Keys" strategy).

### Step 1: Generate Age Key

```bash
# Generate age key for Matrix server
age-keygen -o .matrix-age-key.txt

# View public key
grep 'public key:' .matrix-age-key.txt
# public key: age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p
```

**Security notes:**
- `.matrix-age-key.txt` contains the PRIVATE key
- Add to `.gitignore` immediately
- Back up securely (password manager, encrypted drive)
- Public key goes in `.sops.yaml`

### Step 2: Update SOPS Configuration

Edit `.sops.yaml` to add age key:

```yaml
# .sops.yaml
keys:
  - &ledger_gpg D2A7EC63E350CC488197CB2ED369B07E00FB233E
  - &matrix_age age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p

creation_rules:
  # Matrix secrets: Ledger (local editing) + age (remote deployment)
  - path_regex: nix/secrets/matrix-.*\.yaml$
    key_groups:
      - pgp:
          - *ledger_gpg
        age:
          - *matrix_age

  - path_regex: nix/secrets/turn-.*
    key_groups:
      - pgp:
          - *ledger_gpg
        age:
          - *matrix_age
```

### Step 3: Create and Encrypt Secrets

```bash
# Ensure Ledger is connected and ledger-gpg-agent is running
export GNUPGHOME=~/.gnupg-ledger

# Generate random secrets
TURN_SECRET=$(openssl rand -base64 48)
REGISTRATION_SECRET=$(openssl rand -base64 48)

# Create registration secret file
cat > nix/secrets/matrix-registration.yaml <<EOF
registration_shared_secret: "$REGISTRATION_SECRET"
EOF

# Create TURN secret file (for Synapse)
cat > nix/secrets/matrix-turn.yaml <<EOF
turn_shared_secret: "$TURN_SECRET"
EOF

# Create TURN secret file (for coturn)
echo "$TURN_SECRET" > nix/secrets/turn-secret

# Encrypt with SOPS (Ledger confirmation required)
sops -e -i nix/secrets/matrix-registration.yaml
sops -e -i nix/secrets/matrix-turn.yaml
sops -e -i nix/secrets/turn-secret

# Verify encryption
sops -d nix/secrets/matrix-registration.yaml
# Should require Ledger confirmation and show decrypted content
```

### Step 4: Deploy Age Key to Server

After Terraform creates the instance:

```bash
# Get server IP from Terraform
cd terraform/matrix
MATRIX_IP=$(terraform output -raw matrix_public_ip)
cd ../..

# Deploy age key
scp .matrix-age-key.txt "admin@${MATRIX_IP}:/tmp/age-keys.txt"

ssh "admin@${MATRIX_IP}" <<'EOF'
  sudo mkdir -p /etc/sops
  sudo mv /tmp/age-keys.txt /etc/sops/
  sudo chmod 400 /etc/sops/age-keys.txt
  sudo chown root:root /etc/sops/age-keys.txt
EOF

# Verify
ssh "admin@${MATRIX_IP}" 'sudo ls -la /etc/sops/'
# Should show age-keys.txt with permissions 400
```

### Step 5: Verify Secret Access

```bash
# SSH to server
ssh "admin@${MATRIX_IP}"

# Check SOPS can decrypt (as root, since services run as root)
sudo sops -d /run/secrets/matrix/registration

# Check services have access to secrets
sudo systemctl status matrix-synapse
sudo journalctl -u matrix-synapse -n 50

# If errors about secret files not found, check sops-nix is working:
sudo ls -la /run/secrets/
```

---

## Operations and Maintenance

### Updating Configuration

**For non-critical updates** (config changes, package updates):

```bash
# SSH to server
ssh admin@matrix.example.com

# Pull latest config (if using git)
cd /etc/nixos
sudo git pull

# Or edit config directly
sudo vim /etc/nixos/configuration.nix

# Rebuild
sudo nixos-rebuild switch --flake .#ec2-matrix

# Check services
sudo systemctl status matrix-synapse nginx postgresql coturn
```

**For major updates** (new AMI):

```bash
# 1. Build new AMI
./scripts/deploy-matrix.sh build

# 2. Upload and import
./scripts/deploy-matrix.sh upload
./scripts/deploy-matrix.sh import

# 3. Update Terraform with new AMI ID
# Edit terraform/matrix/terraform.tfvars:
# matrix_ami_id = "ami-new-version"

# 4. Apply (will recreate instance)
cd terraform/matrix
terraform plan  # Review changes
terraform apply

# 5. Verify new instance is healthy
ssh admin@matrix.example.com
sudo systemctl status matrix-synapse
```

**Rollback:**

```bash
# If new AMI has issues, revert terraform.tfvars to previous AMI ID
# and terraform apply again

# Find previous AMI:
aws ec2 describe-images \
  --owners self \
  --filters "Name=tag:Service,Values=matrix" \
  --query 'Images | sort_by(@, &CreationDate) | [-2].ImageId' \
  --output text
```

### Monitoring

**Check service status:**

```bash
ssh admin@matrix.example.com

# All Matrix services
sudo systemctl status matrix-synapse nginx postgresql coturn

# Check logs
sudo journalctl -u matrix-synapse -f
sudo journalctl -u nginx -f
sudo journalctl -u coturn -f

# Test health endpoint
curl http://localhost:8008/health
# Should return: OK

# Test federation
curl https://matrix.example.com/_matrix/client/versions
# Should return JSON with version info
```

**PostgreSQL database size:**

```bash
ssh admin@matrix.example.com
sudo -u postgres psql -c "SELECT pg_size_pretty(pg_database_size('matrix-synapse'));"
```

**Disk usage:**

```bash
ssh admin@matrix.example.com
df -h /
du -sh /var/lib/matrix-synapse/
```

**Federation test:**

Visit [Matrix Federation Tester](https://federationtester.matrix.org/) and enter your `server_name` (e.g., `example.com`).

### Backups

**PostgreSQL database:**

```bash
# On server
ssh admin@matrix.example.com

# Backup database
sudo -u postgres pg_dump matrix-synapse | gzip > /tmp/matrix-backup-$(date +%Y%m%d).sql.gz

# Download to laptop
scp admin@matrix.example.com:/tmp/matrix-backup-*.sql.gz backups/
```

**Automated backup script:**

Create on server at `/usr/local/bin/backup-matrix.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail

BACKUP_DIR="/var/backups/matrix"
TIMESTAMP=$(date +%Y%m%d-%H%M%S)

mkdir -p "$BACKUP_DIR"

# Backup PostgreSQL
sudo -u postgres pg_dump matrix-synapse | gzip > "$BACKUP_DIR/matrix-db-${TIMESTAMP}.sql.gz"

# Backup media store (optional, can be large)
# tar czf "$BACKUP_DIR/matrix-media-${TIMESTAMP}.tar.gz" /var/lib/matrix-synapse/media/

# Upload to S3 (if configured)
# aws s3 cp "$BACKUP_DIR/matrix-db-${TIMESTAMP}.sql.gz" s3://your-backup-bucket/

# Delete old backups (keep 30 days)
find "$BACKUP_DIR" -name "matrix-db-*.sql.gz" -mtime +30 -delete

echo "Backup complete: matrix-db-${TIMESTAMP}.sql.gz"
```

Schedule with cron:

```bash
# Edit crontab
sudo crontab -e

# Add daily backup at 3 AM
0 3 * * * /usr/local/bin/backup-matrix.sh
```

### DNS & Federation Verification

After deployment, verify your Matrix server is discoverable via federation:

**1. Check well-known server delegation:**

```bash
# Should return: {"m.server": "matrix.example.com:443"}
curl https://example.com/.well-known/matrix/server

# Verify correct headers
curl -I https://example.com/.well-known/matrix/server
# Should include:
# Content-Type: application/json
# Access-Control-Allow-Origin: *
```

**2. Check well-known client configuration:**

```bash
# Should return: {"m.homeserver": {"base_url": "https://matrix.example.com"}}
curl https://example.com/.well-known/matrix/client

# Verify CORS headers
curl -I https://example.com/.well-known/matrix/client
# Should include Access-Control-Allow-Origin: *
```

**3. Verify Synapse API is accessible:**

```bash
# Check client API versions endpoint
curl https://matrix.example.com/_matrix/client/versions

# Should return JSON like:
# {"versions": ["r0.0.1", "r0.1.0", ...], "unstable_features": {...}}
```

**4. Test federation (server-to-server):**

```bash
# Query your server's key from another server's perspective
curl https://matrix.example.com/_matrix/key/v2/server

# Should return server signing keys
```

**5. Use Matrix Federation Tester:**

Visit [https://federationtester.matrix.org/](https://federationtester.matrix.org/) and enter your `server_name` (e.g., `example.com`).

**Expected results:**
- ✅ Well-known delegation working
- ✅ Server resolves to matrix.example.com:443
- ✅ TLS certificate valid
- ✅ Server key can be retrieved
- ✅ Federation test successful

**Common issues:**

| Issue | Symptom | Fix |
|-------|---------|-----|
| **DNS not propagated** | `NXDOMAIN` or timeout | Wait 10-15 minutes, check Route 53 records |
| **CORS headers missing** | Browser errors on well-known | Check nginx config has `add_header Access-Control-Allow-Origin *` |
| **Certificate invalid** | TLS errors | Check ACME cert renewal: `systemctl status acme-matrix.example.com.service` |
| **Port 443 unreachable** | Connection refused | Check security group allows 443 from 0.0.0.0/0 |

### Observability (Day One Monitoring)

Production Matrix deployments need proper observability from day one. This section covers Prometheus metrics, Grafana dashboards, and CloudWatch integration.

#### Prometheus Metrics

Synapse exposes comprehensive Prometheus metrics out of the box. Enable the metrics endpoint in your Matrix configuration:

**Update `nix/profiles/matrix-server.nix`:**

```nix
# Matrix Synapse (with metrics enabled)
services.matrix-synapse = {
  enable = true;

  settings = {
    # ... existing settings ...

    # Enable Prometheus metrics
    enable_metrics = true;

    listeners = [
      # Existing client/federation listener
      {
        port = 8008;
        bind_addresses = [ "127.0.0.1" "::1" ];
        type = "http";
        tls = false;
        x_forwarded = true;
        resources = [{ names = [ "client" "federation" ]; compress = true; }];
      }
      # Metrics listener (Prometheus scraping)
      {
        port = 9000;
        bind_addresses = [ "127.0.0.1" ];
        type = "metrics";
        tls = false;
      }
    ];
  };
};
```

**Test metrics endpoint:**

```bash
ssh admin@matrix.example.com
curl http://localhost:9000/_synapse/metrics

# Should return Prometheus-format metrics:
# synapse_http_server_requests_total{...} 123
# synapse_storage_events_persisted_total{...} 456
# ...
```

#### Prometheus Server Setup

**Add Prometheus to your EC2 configuration:**

```nix
# hosts/ec2-matrix.nix
{
  # ... existing config ...

  # Prometheus server
  services.prometheus = {
    enable = true;
    port = 9090;

    # Only listen on localhost (access via SSH tunnel)
    listenAddress = "127.0.0.1";

    scrapeConfigs = [
      {
        job_name = "synapse";
        scrape_interval = "15s";
        static_configs = [{
          targets = [ "127.0.0.1:9000" ];
          labels = {
            instance = "matrix-prod";
            job = "synapse";
          };
        }];
      }
      {
        job_name = "node-exporter";
        scrape_interval = "15s";
        static_configs = [{
          targets = [ "127.0.0.1:9100" ];
          labels = {
            instance = "matrix-prod";
          };
        }];
      }
      {
        job_name = "postgres-exporter";
        scrape_interval = "15s";
        static_configs = [{
          targets = [ "127.0.0.1:9187" ];
          labels = {
            instance = "matrix-prod";
          };
        }];
      }
    ];

    # Retention period
    retentionTime = "30d";
  };

  # Node exporter (system metrics)
  services.prometheus.exporters.node = {
    enable = true;
    port = 9100;
    enabledCollectors = [
      "systemd"
      "filesystem"
      "cpu"
      "meminfo"
      "diskstats"
      "netdev"
    ];
  };

  # PostgreSQL exporter (database metrics)
  services.prometheus.exporters.postgres = {
    enable = true;
    port = 9187;
    runAsLocalSuperUser = true;
  };
}
```

**Access Prometheus UI via SSH tunnel:**

```bash
# From laptop
ssh -L 9090:localhost:9090 admin@matrix.example.com

# Open browser: http://localhost:9090
# Query examples:
# - synapse_http_server_requests_total
# - synapse_storage_events_persisted_total
# - rate(synapse_http_server_requests_total[5m])
```

#### Grafana Dashboard

**Install Grafana on EC2:**

```nix
# hosts/ec2-matrix.nix
{
  # ... existing config ...

  # Grafana for dashboards
  services.grafana = {
    enable = true;
    settings = {
      server = {
        http_addr = "127.0.0.1";
        http_port = 3000;
        domain = "matrix.example.com";
      };

      security = {
        admin_user = "admin";
        admin_password = "$__file{/run/secrets/grafana/admin_password}";
      };

      # Anonymous viewing (optional, for read-only dashboards)
      "auth.anonymous" = {
        enabled = false;
      };
    };

    # Prometheus data source
    provision = {
      enable = true;
      datasources.settings.datasources = [{
        name = "Prometheus";
        type = "prometheus";
        url = "http://127.0.0.1:9090";
        isDefault = true;
      }];

      # Pre-configure Synapse dashboard
      dashboards.settings.providers = [{
        name = "Synapse";
        options.path = "/var/lib/grafana/dashboards";
      }];
    };
  };

  # Store Grafana admin password in SOPS
  sops.secrets."grafana/admin_password" = {
    sopsFile = ../../secrets/grafana-password;
    format = "binary";
    owner = "grafana";
    mode = "0400";
  };
}
```

**Import official Synapse dashboard:**

```bash
# SSH to server
ssh admin@matrix.example.com

# Create dashboard directory
sudo mkdir -p /var/lib/grafana/dashboards

# Download official Synapse dashboard
sudo curl -o /var/lib/grafana/dashboards/synapse.json \
  https://raw.githubusercontent.com/matrix-org/synapse/develop/contrib/grafana/synapse.json

# Reload Grafana
sudo systemctl reload grafana
```

**Access Grafana via SSH tunnel:**

```bash
# From laptop
ssh -L 3000:localhost:3000 admin@matrix.example.com

# Open browser: http://localhost:3000
# Login: admin / <your-password>
# Navigate to: Dashboards → Synapse
```

**Official Synapse Dashboard** (Dashboard ID: 19419)
- Shows: HTTP request rates, event persistence, cache hit rates
- Alerts: Database lag, replication lag, federation errors
- Import from: https://grafana.com/grafana/dashboards/19419

#### CloudWatch Integration

For native AWS monitoring and alarms, enable CloudWatch agent:

**Add CloudWatch agent to NixOS configuration:**

```nix
# hosts/ec2-matrix.nix
{
  # ... existing config ...

  # CloudWatch agent for AWS-native monitoring
  services.amazon-cloudwatch-agent = {
    enable = true;
  };

  # CloudWatch agent configuration
  environment.etc."amazon-cloudwatch-agent/config.json".text = builtins.toJSON {
    agent = {
      metrics_collection_interval = 60;
      run_as_user = "cwagent";
    };

    metrics = {
      namespace = "Matrix/EC2";
      metrics_collected = {
        cpu = {
          measurement = [
            { name = "cpu_usage_idle"; rename = "CPU_IDLE"; unit = "Percent"; }
            { name = "cpu_usage_iowait"; rename = "CPU_IOWAIT"; unit = "Percent"; }
          ];
          metrics_collection_interval = 60;
          totalcpu = false;
        };

        disk = {
          measurement = [
            { name = "used_percent"; rename = "DISK_USED"; unit = "Percent"; }
            { name = "free"; rename = "DISK_FREE"; unit = "Gigabytes"; }
          ];
          metrics_collection_interval = 60;
          resources = [ "/" ];
        };

        diskio = {
          measurement = [
            { name = "io_time"; unit = "Milliseconds"; }
            { name = "read_bytes"; unit = "Bytes"; }
            { name = "write_bytes"; unit = "Bytes"; }
          ];
          metrics_collection_interval = 60;
        };

        mem = {
          measurement = [
            { name = "mem_used_percent"; rename = "MEM_USED"; unit = "Percent"; }
          ];
          metrics_collection_interval = 60;
        };

        netstat = {
          measurement = [
            { name = "tcp_established"; }
            { name = "tcp_time_wait"; }
          ];
          metrics_collection_interval = 60;
        };
      };
    };

    logs = {
      logs_collected = {
        files = {
          collect_list = [
            {
              file_path = "/var/log/matrix-synapse/homeserver.log";
              log_group_name = "/matrix/synapse";
              log_stream_name = "{instance_id}";
              timezone = "UTC";
            }
            {
              file_path = "/var/log/nginx/access.log";
              log_group_name = "/matrix/nginx";
              log_stream_name = "{instance_id}/access";
              timezone = "UTC";
            }
            {
              file_path = "/var/log/nginx/error.log";
              log_group_name = "/matrix/nginx";
              log_stream_name = "{instance_id}/error";
              timezone = "UTC";
            }
          ];
        };
      };
    };
  };

  # Ensure log directories exist
  systemd.tmpfiles.rules = [
    "d /var/log/matrix-synapse 0755 matrix-synapse matrix-synapse -"
    "d /var/log/nginx 0755 nginx nginx -"
  ];
}
```

**Add CloudWatch alarms to Terranix:**

```nix
# nix/infra/matrix.nix
{
  # ... existing resources ...

  # CloudWatch Log Groups
  resource.aws_cloudwatch_log_group.matrix_synapse = {
    name = "/matrix/synapse";
    retention_in_days = 30;

    tags = {
      Name = "matrix-synapse-logs";
      Service = "matrix";
    };
  };

  resource.aws_cloudwatch_log_group.matrix_nginx = {
    name = "/matrix/nginx";
    retention_in_days = 14;

    tags = {
      Name = "matrix-nginx-logs";
      Service = "matrix";
    };
  };

  # SNS Topic for alerts (optional)
  resource.aws_sns_topic.matrix_alerts = {
    name = "matrix-homeserver-alerts";

    tags = {
      Name = "matrix-alerts";
      Service = "matrix";
    };
  };

  resource.aws_sns_topic_subscription.matrix_email = {
    topic_arn = "\${aws_sns_topic.matrix_alerts.arn}";
    protocol = "email";
    endpoint = "admin@example.com";  # Replace with your email
  };

  # CPU Alarm
  resource.aws_cloudwatch_metric_alarm.matrix_cpu_high = {
    alarm_name = "matrix-high-cpu";
    comparison_operator = "GreaterThanThreshold";
    evaluation_periods = 2;
    metric_name = "CPUUtilization";
    namespace = "AWS/EC2";
    period = 300;
    statistic = "Average";
    threshold = 80;
    alarm_description = "Alert when CPU exceeds 80% for 10 minutes";
    alarm_actions = [ "\${aws_sns_topic.matrix_alerts.arn}" ];

    dimensions = {
      InstanceId = "\${aws_instance.matrix.id}";
    };

    tags = {
      Name = "matrix-cpu-alarm";
    };
  };

  # Memory Alarm (requires CloudWatch agent)
  resource.aws_cloudwatch_metric_alarm.matrix_memory_high = {
    alarm_name = "matrix-high-memory";
    comparison_operator = "GreaterThanThreshold";
    evaluation_periods = 2;
    metric_name = "MEM_USED";
    namespace = "Matrix/EC2";
    period = 300;
    statistic = "Average";
    threshold = 85;
    alarm_description = "Alert when memory usage exceeds 85%";
    alarm_actions = [ "\${aws_sns_topic.matrix_alerts.arn}" ];

    dimensions = {
      InstanceId = "\${aws_instance.matrix.id}";
    };

    tags = {
      Name = "matrix-memory-alarm";
    };
  };

  # Disk Alarm
  resource.aws_cloudwatch_metric_alarm.matrix_disk_high = {
    alarm_name = "matrix-high-disk";
    comparison_operator = "GreaterThanThreshold";
    evaluation_periods = 1;
    metric_name = "DISK_USED";
    namespace = "Matrix/EC2";
    period = 300;
    statistic = "Average";
    threshold = 80;
    alarm_description = "Alert when disk usage exceeds 80%";
    alarm_actions = [ "\${aws_sns_topic.matrix_alerts.arn}" ];

    dimensions = {
      InstanceId = "\${aws_instance.matrix.id}";
      path = "/";
      device = "nvme0n1p1";
      fstype = "ext4";
    };

    tags = {
      Name = "matrix-disk-alarm";
    };
  };

  # Status Check Failed Alarm
  resource.aws_cloudwatch_metric_alarm.matrix_status_check = {
    alarm_name = "matrix-status-check-failed";
    comparison_operator = "GreaterThanThreshold";
    evaluation_periods = 2;
    metric_name = "StatusCheckFailed";
    namespace = "AWS/EC2";
    period = 60;
    statistic = "Maximum";
    threshold = 0;
    alarm_description = "Alert when EC2 status checks fail";
    alarm_actions = [ "\${aws_sns_topic.matrix_alerts.arn}" ];

    dimensions = {
      InstanceId = "\${aws_instance.matrix.id}";
    };

    tags = {
      Name = "matrix-status-check-alarm";
    };
  };

  # Synapse Error Log Alarm (pattern matching)
  resource.aws_cloudwatch_log_metric_filter.synapse_errors = {
    name = "synapse-error-count";
    log_group_name = "\${aws_cloudwatch_log_group.matrix_synapse.name}";
    pattern = "[ERROR]";

    metric_transformation = {
      name = "SynapseErrorCount";
      namespace = "Matrix/Logs";
      value = "1";
      default_value = 0;
    };
  };

  resource.aws_cloudwatch_metric_alarm.matrix_synapse_errors = {
    alarm_name = "matrix-synapse-errors";
    comparison_operator = "GreaterThanThreshold";
    evaluation_periods = 1;
    metric_name = "SynapseErrorCount";
    namespace = "Matrix/Logs";
    period = 300;
    statistic = "Sum";
    threshold = 10;
    alarm_description = "Alert when Synapse logs more than 10 errors in 5 minutes";
    alarm_actions = [ "\${aws_sns_topic.matrix_alerts.arn}" ];
    treat_missing_data = "notBreaching";

    tags = {
      Name = "matrix-synapse-errors-alarm";
    };
  };
}
```

**View CloudWatch metrics:**

```bash
# Via AWS CLI
aws cloudwatch get-metric-statistics \
  --namespace AWS/EC2 \
  --metric-name CPUUtilization \
  --dimensions Name=InstanceId,Value=i-xxxxx \
  --start-time 2025-01-01T00:00:00Z \
  --end-time 2025-01-01T23:59:59Z \
  --period 3600 \
  --statistics Average

# Or via AWS Console:
# CloudWatch → Dashboards → Create dashboard → Add widgets
```

#### Observability Quick Reference

**Metrics Endpoints:**

| Service | Endpoint | Port | What it shows |
|---------|----------|------|---------------|
| **Synapse** | `/_synapse/metrics` | 9000 | HTTP requests, events persisted, cache hits, DB queries |
| **Node Exporter** | `/metrics` | 9100 | CPU, memory, disk, network, systemd units |
| **PostgreSQL** | `/metrics` | 9187 | DB connections, queries, table sizes, replication lag |
| **Prometheus** | UI | 9090 | Time-series database and query interface |
| **Grafana** | UI | 3000 | Dashboards and visualizations |

**Key Synapse Metrics to Watch:**

```promql
# HTTP request rate
rate(synapse_http_server_requests_total[5m])

# Event persistence rate
rate(synapse_storage_events_persisted_total[5m])

# Database query time (95th percentile)
histogram_quantile(0.95, rate(synapse_storage_schedule_time_bucket[5m]))

# Federation send queue size
synapse_federation_send_queue_presence_changed_size

# Cache hit rate
rate(synapse_util_caches_cache_hits[5m]) / (rate(synapse_util_caches_cache_hits[5m]) + rate(synapse_util_caches_cache_misses[5m]))

# Active users (daily)
synapse_admin_mau:current

# Background jobs queue length
synapse_background_process_in_flight_count
```

**Alerting Rules (Prometheus):**

Create `/etc/prometheus/alert.rules.yml`:

```yaml
groups:
  - name: synapse
    interval: 30s
    rules:
      - alert: SynapseDown
        expr: up{job="synapse"} == 0
        for: 5m
        labels:
          severity: critical
        annotations:
          summary: "Synapse is down"
          description: "Synapse has been down for more than 5 minutes."

      - alert: HighDatabaseLoad
        expr: rate(synapse_storage_schedule_time_sum[5m]) / rate(synapse_storage_schedule_time_count[5m]) > 0.5
        for: 10m
        labels:
          severity: warning
        annotations:
          summary: "High database query time"
          description: "Database queries are taking >500ms on average."

      - alert: HighMemoryUsage
        expr: (node_memory_MemTotal_bytes - node_memory_MemAvailable_bytes) / node_memory_MemTotal_bytes > 0.9
        for: 10m
        labels:
          severity: warning
        annotations:
          summary: "High memory usage"
          description: "Memory usage is above 90%."

      - alert: DiskAlmostFull
        expr: (node_filesystem_avail_bytes{mountpoint="/"} / node_filesystem_size_bytes{mountpoint="/"}) < 0.15
        for: 5m
        labels:
          severity: warning
        annotations:
          summary: "Disk almost full"
          description: "Disk usage is above 85%."
```

**Update Prometheus config to load rules:**

```nix
services.prometheus = {
  enable = true;
  # ... existing config ...

  ruleFiles = [
    /etc/prometheus/alert.rules.yml
  ];
};
```

#### Logging Best Practices

**Synapse logging configuration:**

```nix
# hosts/ec2-matrix.nix
services.matrix-synapse = {
  # ... existing settings ...

  extraConfigFiles = [
    # Logging configuration
    (pkgs.writeText "synapse-logging.yaml" ''
      version: 1
      formatters:
        precise:
          format: '%(asctime)s - %(name)s - %(lineno)d - %(levelname)s - %(request)s - %(message)s'
      handlers:
        file:
          class: logging.handlers.RotatingFileHandler
          formatter: precise
          filename: /var/log/matrix-synapse/homeserver.log
          maxBytes: 104857600  # 100MB
          backupCount: 10
          encoding: utf8
        console:
          class: logging.StreamHandler
          formatter: precise
      loggers:
        synapse:
          level: INFO
        synapse.storage.SQL:
          level: WARNING  # Reduce SQL query logging
      root:
        level: INFO
        handlers: [file, console]
    '')
  ];
};
```

**View aggregated logs:**

```bash
# Synapse logs
sudo journalctl -u matrix-synapse -f --since "10 minutes ago"

# All Matrix-related services
sudo journalctl -f _SYSTEMD_UNIT=matrix-synapse.service _SYSTEMD_UNIT=nginx.service _SYSTEMD_UNIT=postgresql.service

# Search for errors
sudo journalctl -u matrix-synapse --grep=ERROR --since today

# Export logs to file
sudo journalctl -u matrix-synapse --since "2025-01-01" --until "2025-01-02" > synapse.log
```

#### Complete Observability Stack

**Summary of what you'll have:**

✅ **Prometheus** - Time-series metrics database (CPU, memory, disk, Synapse metrics)
✅ **Grafana** - Visual dashboards with official Synapse dashboard
✅ **Node Exporter** - System-level metrics (CPU, disk, network)
✅ **PostgreSQL Exporter** - Database performance metrics
✅ **CloudWatch Agent** - AWS-native metrics and logs
✅ **CloudWatch Alarms** - Email/SNS alerts for critical issues
✅ **Health Checks** - Route 53 monitoring for uptime
✅ **Log Aggregation** - Centralized logging in CloudWatch

**Cost estimate (AWS CloudWatch):**

| Component | Cost/month |
|-----------|------------|
| CloudWatch Logs (2 GB/month) | ~$1.00 |
| CloudWatch Metrics (custom metrics) | ~$0.30 |
| CloudWatch Alarms (5 alarms) | ~$0.50 |
| SNS (email notifications) | ~$0.00 |
| **Total** | **~$1.80/month** |

Prometheus/Grafana on the EC2 instance are included in your existing compute costs.

### Health Checks

Synapse exposes a `/health` endpoint on each listener for monitoring and load balancer health checks.

**Manual health check:**

```bash
# Check Synapse health endpoint
curl http://localhost:8008/health

# Should return: OK (with 200 status)
```

**Configure Route 53 health check (for failover/monitoring):**

Add to `nix/infra/matrix.nix`:

```nix
# Route 53 health check for Matrix server
resource.aws_route53_health_check.matrix = {
  fqdn = "matrix.\${var.domain}";
  port = 443;
  type = "HTTPS";
  resource_path = "/_matrix/client/versions";  # Synapse version endpoint
  failure_threshold = 3;
  request_interval = 30;

  tags = {
    Name = "matrix-homeserver-health";
  };
};

# CloudWatch alarm for health check failures
resource.aws_cloudwatch_metric_alarm.matrix_unhealthy = {
  alarm_name = "matrix-homeserver-unhealthy";
  comparison_operator = "LessThanThreshold";
  evaluation_periods = 2;
  metric_name = "HealthCheckStatus";
  namespace = "AWS/Route53";
  period = 60;
  statistic = "Minimum";
  threshold = 1;
  alarm_description = "Alert when Matrix homeserver health check fails";

  dimensions = {
    HealthCheckId = "\${aws_route53_health_check.matrix.id}";
  };

  # Optional: Add SNS topic for email/SMS alerts
  # alarm_actions = ["\${aws_sns_topic.alerts.arn}"];
};
```

**For Application Load Balancer (if using workers):**

```nix
# ALB target group with health check
resource.aws_lb_target_group.matrix = {
  name = "matrix-synapse-tg";
  port = 8008;
  protocol = "HTTP";
  vpc_id = "\${aws_vpc.main.id}";

  health_check = {
    enabled = true;
    path = "/health";  # Synapse health endpoint
    protocol = "HTTP";
    matcher = "200";
    interval = 30;
    timeout = 5;
    healthy_threshold = 2;
    unhealthy_threshold = 3;
  };

  tags = {
    Name = "matrix-synapse-target-group";
  };
};
```

**Custom monitoring script:**

Create `/usr/local/bin/check-matrix-health.sh` on server:

```bash
#!/usr/bin/env bash
set -euo pipefail

ENDPOINTS=(
  "http://localhost:8008/health"
  "http://localhost:8008/_matrix/client/versions"
  "https://matrix.example.com/_matrix/client/versions"
)

for endpoint in "${ENDPOINTS[@]}"; do
  if ! curl -f -s "$endpoint" > /dev/null 2>&1; then
    echo "ERROR: Health check failed for $endpoint"
    exit 1
  fi
done

echo "All health checks passed"
exit 0
```

**Systemd timer for periodic health checks:**

```nix
# Add to hosts/ec2-matrix.nix
systemd.services.matrix-health-check = {
  description = "Matrix homeserver health check";
  serviceConfig = {
    Type = "oneshot";
    ExecStart = "${pkgs.bash}/bin/bash /usr/local/bin/check-matrix-health.sh";
  };
};

systemd.timers.matrix-health-check = {
  description = "Run Matrix health check every 5 minutes";
  wantedBy = [ "timers.target" ];
  timerConfig = {
    OnBootSec = "5min";
    OnUnitActiveSec = "5min";
    Unit = "matrix-health-check.service";
  };
};
```

### Creating Admin Users

After initial deployment and verification:

```bash
ssh admin@matrix.example.com

# Create admin user (requires registration_shared_secret)
sudo -u matrix-synapse register_new_matrix_user \
  -c /var/lib/matrix-synapse/homeserver.yaml \
  --user alice \
  --admin

# Prompts for password, creates @alice:example.com with admin privileges
```

### Scaling Considerations

**When to scale up:**

| Metric | Threshold | Action |
|--------|-----------|--------|
| **CPU** | Sustained > 70% | Upgrade to t3.large or c6i.large |
| **RAM** | > 3.5 GB used | Upgrade to t3.large (8 GB RAM) |
| **Disk** | > 40 GB used | Expand EBS volume |
| **Database** | > 10 GB | Enable workers, optimize DB |

**Vertical scaling** (bigger instance):

```bash
# Edit terraform/matrix/terraform.tfvars
instance_type = "t3.large"  # Was t3.medium

# Apply
cd terraform/matrix
terraform plan
terraform apply  # Will stop and restart instance
```

**Horizontal scaling** (Matrix workers):

See [Synapse workers documentation](https://matrix-org.github.io/synapse/latest/workers.html) - requires additional Terraform resources (load balancer, multiple instances, shared PostgreSQL).

---

## Design Decisions

### Why Terraform Manages EIP Association

This guide uses Terraform's `aws_eip_association` resource instead of a bash script in `user_data` for several important reasons:

**✅ Advantages of Terraform-managed EIP:**

1. **Declarative Infrastructure** - Terraform tracks association state in its state file, handles failures gracefully, and can recreate associations on infrastructure updates

2. **No IAM Bloat** - Instance doesn't need `ec2:AssociateAddress`, `ec2:DescribeAddresses`, or `ec2:DisassociateAddress` permissions, reducing attack surface

3. **No Race Conditions** - Terraform waits for instance to reach "running" state before attempting association, avoiding boot-time races

4. **No Dependencies** - Instance doesn't need AWS CLI or Python boto3 installed, keeping the image minimal

5. **Idempotent Operations** - Terraform ensures association exists and is correct, handling reassociation automatically if it drifts

6. **Better Error Handling** - Terraform fails fast with clear error messages if association fails, rather than silently failing in user_data

7. **Easier Testing** - Can test EIP association with `terraform plan` before applying

**❌ Anti-pattern (what we DON'T do):**

```bash
# user_data script (BAD - fragile and requires extra IAM permissions)
#!/bin/bash
INSTANCE_ID=$(ec2-metadata --instance-id | cut -d' ' -f2)
aws ec2 associate-address \
  --instance-id "$INSTANCE_ID" \
  --allocation-id "${EIP_ALLOCATION_ID}" \
  --region us-west-2
```

**Problems with user_data approach:**
- Requires AWS CLI installed in AMI
- Needs IAM role with EC2 permissions
- Can fail silently (logs only in cloud-init)
- Race condition if metadata service is slow
- No rollback on failure
- Hard to debug

**✅ Correct approach (what we DO):**

```nix
# Terraform manages it declaratively (GOOD)
resource.aws_eip_association.matrix = {
  allocation_id = "\${aws_eip.matrix.id}";
  instance_id = "\${aws_instance.matrix.id}";
};
```

**Benefits:**
- Single source of truth (Terraform state)
- No extra dependencies
- No extra IAM permissions
- Automatic retry on transient failures
- Clear error messages
- Easy to test with `terraform plan`

This is the **intended Terraform way** to bind Elastic IPs to EC2 instances, as documented in [AWS Provider documentation](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/eip_association).

### Why Baked AMI Over Dynamic Configuration

**Baked AMI (our approach):**
- NixOS configuration "frozen" into AMI
- Fast boot time (2-3 minutes to full operation)
- No external dependencies during boot
- Immutable infrastructure principle
- Easy rollback (launch previous AMI)

**Dynamic configuration (alternative):**
- Clone Git repo during boot
- Run `nixos-rebuild` on first boot
- Requires internet access and Nix binary cache
- Slow boot time (10-20 minutes)
- Boot can fail if GitHub/cache is down

For production Matrix deployments, baked AMIs provide reliability and speed at the cost of slightly more complex CI/CD (need to rebuild AMI for updates).

### Why Native S3 Locking (Not DynamoDB)

**Old approach (pre-Terraform 1.10):**
- Required separate DynamoDB table for state locking
- Added cost (~$0.25-1/month for small workloads)
- Extra resource to manage and monitor
- More complex IAM permissions

**New approach (Terraform 1.10+):**
```nix
backend.s3 = {
  bucket = "wikigen-terraform-state";
  key = "matrix/terraform.tfstate";
  region = "us-west-2";
  encrypt = true;
  use_lockfile = true;  # Native S3 locking - no DynamoDB needed!
};
```

**Benefits of native S3 locking:**
- ✅ **Simpler** - One resource (S3) instead of two (S3 + DynamoDB)
- ✅ **Cheaper** - No DynamoDB costs
- ✅ **Fewer permissions** - No DynamoDB IAM permissions needed
- ✅ **Less to manage** - No DynamoDB table lifecycle to worry about
- ✅ **Same reliability** - S3 is just as reliable as DynamoDB

**How it works:**
Terraform creates a `.tflock` file in S3 alongside your state file. It uses S3's strong consistency and conditional writes to implement locking, eliminating the need for DynamoDB.

**Migration from DynamoDB:**
If you're migrating from an existing DynamoDB-based setup:

1. Update backend config to use `use_lockfile = true`
2. Run `terraform init -migrate-state`
3. Terraform will migrate your state and switch to S3-native locking
4. Delete the old DynamoDB table (after verifying everything works)

**When to still use DynamoDB:**
- Terraform < 1.10 (upgrade recommended)
- Need centralized lock monitoring across many projects
- Already have DynamoDB infrastructure/tooling

For new deployments with Terraform 1.10+, native S3 locking is the **recommended approach**.

---

## Troubleshooting

### AMI Build Failures

**Symptom:** `nix build .#ec2-matrix-image` fails

**Diagnosis:**

```bash
# Check Linux builder is running
ssh -p 31022 -i /etc/nix/builder_ed25519 builder@localhost

# Check builder logs
tail -f ~/Library/Logs/nix-linux-builder/stderr-aarch64.log

# Restart builder (if needed)
darwin-rebuild switch --flake .#wikigen-mac
```

**Common issues:**
- **Builder out of disk**: Default is 20 GB, may need more for large builds
- **Network issues**: Firewall blocking Nix binary cache
- **Import errors**: Check all module imports in `hosts/ec2-matrix.nix`

### AMI Import Hangs

**Symptom:** `aws ec2 import-image` stuck in "active" status for hours

**Diagnosis:**

```bash
# Check import task details
aws ec2 describe-import-image-tasks --import-task-ids import-ami-xxxxx

# Look for errors in StatusMessage field
```

**Common issues:**
- **VHD format issues**: Ensure nixos-generators used "amazon" format
- **File size**: > 5 TB imports are not supported
- **S3 permissions**: IAM role needs access to bucket

**Workaround:**

Cancel and retry:

```bash
aws ec2 cancel-import-task --import-task-id import-ami-xxxxx
./scripts/deploy-matrix.sh import
```

### Instance Won't Boot

**Symptom:** EC2 instance shows "running" but SSH times out

**Diagnosis:**

```bash
# Get system log (requires ~5 minutes after launch)
aws ec2 get-console-output --instance-id i-xxxxx

# Check for errors in boot process
```

**Common issues:**
- **SOPS age key missing**: Services fail to start without secrets
- **NixOS configuration error**: Check for syntax errors in config
- **Slow first boot**: NixOS may need 2-3 minutes for initial setup

**Recovery:**

1. Stop instance
2. Detach root volume
3. Attach to another instance
4. Mount and fix configuration
5. Re-attach and start

### Services Not Starting

**Symptom:** `systemctl status matrix-synapse` shows failed

**Diagnosis:**

```bash
# Check service logs
sudo journalctl -u matrix-synapse -n 100

# Common errors:
# - "Failed to decrypt secret": SOPS age key issue
# - "Database connection failed": PostgreSQL not ready
# - "Port already in use": Another service using port 8008
```

**Fixes:**

**SOPS errors:**

```bash
# Verify age key exists
sudo ls -la /etc/sops/age-keys.txt

# Verify SOPS can decrypt
sudo sops -d /run/secrets/matrix/registration

# If fails, redeploy age key from laptop
scp .matrix-age-key.txt admin@matrix.example.com:/tmp/
ssh admin@matrix.example.com 'sudo mv /tmp/age-keys.txt /etc/sops/ && sudo chmod 400 /etc/sops/age-keys.txt'
```

**PostgreSQL not ready:**

```bash
# Check PostgreSQL status
sudo systemctl status postgresql

# Manually start if needed
sudo systemctl start postgresql

# Check Synapse can connect
sudo -u matrix-synapse psql -h /run/postgresql -U matrix-synapse -d matrix-synapse -c '\conninfo'
```

### DNS Not Resolving

**Symptom:** `dig matrix.example.com` returns NXDOMAIN

**Diagnosis:**

```bash
# Check Route 53 records exist
aws route53 list-resource-record-sets --hosted-zone-id Z1234567890ABC

# Check nameservers at registrar
dig +short NS example.com

# Compare with AWS nameservers
aws route53 get-hosted-zone --id Z1234567890ABC
```

**Fixes:**

- **Nameservers not updated**: Update at domain registrar to AWS nameservers
- **Terraform didn't apply**: Re-run `terraform apply` in `terraform/matrix/`
- **Wrong zone ID**: Check `route53_zone_id` in `terraform.tfvars`

### ACME Certificate Failures

**Symptom:** `systemctl status acme-matrix.example.com.service` failed

**Diagnosis:**

```bash
# Check ACME service logs
sudo journalctl -u acme-matrix.example.com.service

# Common errors:
# - "DNS challenge failed": DNS not propagated yet
# - "Connection timeout": Port 80 not accessible
# - "Too many requests": Let's Encrypt rate limit
```

**Fixes:**

**DNS not propagated:**

Wait 10-15 minutes for DNS propagation, then retry:

```bash
sudo systemctl restart acme-matrix.example.com.service
```

**Port 80 blocked:**

Check security group allows port 80 from 0.0.0.0/0:

```bash
aws ec2 describe-security-groups \
  --filters "Name=tag:Name,Values=matrix-homeserver-sg" \
  --query 'SecurityGroups[0].IpPermissions'
```

**Rate limit hit:**

Let's Encrypt has rate limits (50 certs per domain per week). If hit, wait or use staging for testing:

```nix
# In matrix-server.nix (for testing only)
security.acme.server = "https://acme-staging-v02.api.letsencrypt.org/directory";
```

### Federation Not Working

**Symptom:** Can't message users on other homeservers

**Diagnosis:**

1. **Test with Matrix Federation Tester**:
   - Visit [https://federationtester.matrix.org/](https://federationtester.matrix.org/)
   - Enter your `server_name` (e.g., `example.com`)
   - Review all checks

2. **Check Synapse logs**:
   ```bash
   sudo journalctl -u matrix-synapse | grep -i federation
   # Look for connection errors or certificate issues
   ```

3. **Verify well-known server delegation**:
   ```bash
   # Check well-known endpoint
   curl -v https://example.com/.well-known/matrix/server
   # Expected: {"m.server": "matrix.example.com:443"}

   # Check headers include CORS
   curl -I https://example.com/.well-known/matrix/server
   # Should have: Access-Control-Allow-Origin: *
   ```

4. **Test server-to-server federation**:
   ```bash
   # Check your server's signing keys are retrievable
   curl https://matrix.example.com/_matrix/key/v2/server
   # Should return JSON with "server_name" and "verify_keys"
   ```

5. **DNS Resolution from external perspective**:
   ```bash
   # Use external DNS resolver
   dig @8.8.8.8 matrix.example.com
   # Should resolve to your Elastic IP

   # Check SRV record (if you set one up)
   dig @8.8.8.8 _matrix._tcp.example.com SRV
   ```

**Common issues:**

| Issue | Symptom | Fix |
|-------|---------|-----|
| **Well-known not served** | Federation tester fails on delegation | Check nginx config serves `/.well-known/matrix/server` correctly |
| **CORS headers missing** | Browser federation errors | Add `Access-Control-Allow-Origin: *` header in nginx |
| **TLS certificate invalid** | Federation test shows cert error | Check ACME: `systemctl status acme-matrix.example.com.service` |
| **Wrong server_name** | "Server not found" error | Ensure `server_name` in Synapse matches domain in well-known |
| **Firewall blocking** | Connection timeout | Check security group allows 443 from 0.0.0.0/0 |
| **Synapse not listening** | Connection refused | Check Synapse is bound to `127.0.0.1:8008` and nginx is proxying |

**Step-by-step federation debug:**

```bash
# 1. Check well-known is served correctly
curl https://example.com/.well-known/matrix/server
# Expected: {"m.server": "matrix.example.com:443"}

# 2. Check Synapse is accessible via nginx
curl https://matrix.example.com/_matrix/client/versions
# Expected: JSON response with version list

# 3. Check server keys are retrievable
curl https://matrix.example.com/_matrix/key/v2/server
# Expected: JSON with "server_name": "example.com"

# 4. Test federation from another server
# Try messaging a user on a known working server (e.g., @user:matrix.org)

# 5. Check Synapse logs for incoming federation attempts
ssh admin@matrix.example.com
sudo journalctl -u matrix-synapse | grep federation | tail -50
```

**Port 8448 note:**
- **Not needed** if using `.well-known` delegation (our setup)
- Matrix federation defaults to port 8448, but `.well-known` tells other servers to use 443
- Only open 8448 if you're NOT using `.well-known` delegation

---

## Advanced Topics

### Multi-Region Deployment

Deploy Matrix in multiple AWS regions for disaster recovery:

**Architecture:**
- Primary region: us-west-2 (active)
- Secondary region: us-east-1 (standby)
- Route 53 health checks + failover routing
- PostgreSQL replication (logical replication or pgBackRest)

**Terraform changes:**

```nix
# nix/infra/matrix-multi-region.nix
{
  # Primary region module
  module.matrix_primary = {
    source = "./matrix";
    region = "us-west-2";
    # ... other vars
  };

  # Secondary region module
  module.matrix_secondary = {
    source = "./matrix";
    region = "us-east-1";
    # ... other vars
  };

  # Route 53 health check
  resource.aws_route53_health_check.matrix_primary = {
    fqdn = "matrix.example.com";
    port = 443;
    type = "HTTPS";
    resource_path = "/_matrix/client/versions";
    # ... monitoring settings
  };

  # Failover DNS
  resource.aws_route53_record.matrix_failover = {
    # Failover routing policy based on health check
    # ...
  };
}
```

### Blue-Green Deployments

Deploy new version without downtime:

**Approach:**

1. Build new AMI (green)
2. Launch new instance with green AMI
3. Test green instance (health checks)
4. Update EIP to point to green instance
5. Keep blue instance running for 24h (rollback window)
6. Terminate blue instance

**Terraform module:**

```nix
# Support blue/green with count and lifecycle
resource.aws_instance.matrix = {
  count = 2;  # Blue and green
  ami = "\${var.matrix_ami_id_${count.index == 0 ? "blue" : "green"}}";
  # ...

  lifecycle = {
    create_before_destroy = true;
    ignore_changes = [ "ami" ];
  };
};

# EIP association controlled by variable
resource.aws_eip_association.matrix = {
  instance_id = "\${aws_instance.matrix[var.active_instance].id}";
  allocation_id = "\${aws_eip.matrix.id}";
};
```

### Matrix Workers

Scale Synapse horizontally with workers:

See [Synapse workers documentation](https://matrix-org.github.io/synapse/latest/workers.html) and [nixos-matrix-modules](https://github.com/D4ndellion/nixos-matrix-modules) for NixOS worker configuration.

**Architecture:**
- Main process: Handles background tasks, user directories
- Generic workers: Handle client sync, media, federation
- PostgreSQL: Shared database
- Redis: Shared cache/coordination
- Load balancer: Distributes requests

**Terraform additions:**
- Application Load Balancer
- Target groups for worker endpoints
- Auto-scaling group for workers
- Shared RDS PostgreSQL (instead of local)
- ElastiCache Redis

### Cost Optimization

**Current costs** (us-west-2, approximate monthly):

| Resource | Cost |
|----------|------|
| t3.medium instance | $30 |
| 50 GB EBS gp3 | $4 |
| Elastic IP | $3.60 |
| Data transfer (10 GB out) | $0.90 |
| Route 53 (1 hosted zone) | $0.50 |
| **Total** | **~$39/month** |

**Optimizations:**

1. **Use Graviton** (ARM):
   - Build `ec2-matrix-image-arm` instead
   - Switch to `t4g.medium` (20% cheaper)
   - Savings: ~$6/month

2. **Reserved Instance** (1-year term):
   - Commit to 1 year for 30-40% discount
   - Savings: ~$10/month

3. **Savings Plan**:
   - Flexible commitment across instance types
   - Savings: ~$8/month

4. **S3 Lifecycle**:
   - Already configured (90-day deletion)
   - Ensure old AMIs are deregistered

5. **Spot Instances** (not recommended for Matrix):
   - 70-90% discount but can be interrupted
   - Only for non-production testing

### Monitoring with CloudWatch

Add CloudWatch monitoring to Terranix config:

```nix
# nix/infra/matrix.nix additions

resource.aws_cloudwatch_log_group.matrix_synapse = {
  name = "/aws/ec2/matrix/synapse";
  retention_in_days = 30;
};

resource.aws_cloudwatch_metric_alarm.matrix_cpu = {
  alarm_name = "matrix-high-cpu";
  comparison_operator = "GreaterThanThreshold";
  evaluation_periods = 2;
  metric_name = "CPUUtilization";
  namespace = "AWS/EC2";
  period = 300;
  statistic = "Average";
  threshold = 80;
  alarm_description = "Alert when CPU exceeds 80%";
  dimensions = {
    InstanceId = "\${aws_instance.matrix.id}";
  };
};

# Similar alarms for memory, disk, etc.
```

### Automated Testing

Test Matrix deployment with NixOS VM tests:

```nix
# tests/matrix-test.nix
import <nixpkgs/nixos/tests/make-test-python.nix> ({ pkgs, ... }: {
  name = "matrix-homeserver-test";

  nodes.server = { ... }: {
    imports = [ ../hosts/ec2-matrix.nix ];
    # Override for testing
    services.matrix-synapse.settings.server_name = "test.local";
  };

  testScript = ''
    start_all()
    server.wait_for_unit("matrix-synapse.service")
    server.wait_for_unit("nginx.service")
    server.wait_for_unit("postgresql.service")

    # Test API endpoint
    server.succeed("curl -f http://localhost:8008/_matrix/client/versions")

    # Test ACME (skipped in test, needs real domain)
    # server.succeed("curl -f https://matrix.test.local/_matrix/client/versions")
  '';
})
```

Run test:

```bash
nix-build tests/matrix-test.nix
# Opens VM, runs tests, reports results
```

---

## Summary

This deployment approach provides:

✅ **Reproducible infrastructure** via Terranix
✅ **Immutable deployments** via baked AMIs
✅ **Version control** for all configuration
✅ **Disaster recovery** from Git repository
✅ **Secret management** with SOPS + age keys
✅ **Automation** with deployment scripts
✅ **Production-ready** Matrix homeserver

**Next steps:**

1. Customize `domain` and other variables in configs
2. Run `./scripts/deploy-matrix.sh all` to deploy
3. Create admin user and test federation
4. Set up backups and monitoring
5. Invite users to your homeserver!

**Cost:** ~$39/month for small-to-medium community (< 1000 users)

**Further reading:**

- [Matrix Server Setup](../../future/matrix.md) - Original Matrix deployment guide
- [SOPS Remote Deployment](../secrets-management/sops.md#remote-deployment-strategies) - Secrets management strategies
- [Cloud Deployment Overview](./cloud.md) - General cloud deployment patterns
- [Synapse Documentation](https://matrix-org.github.io/synapse/latest/) - Official Synapse docs
- [Terranix Documentation](https://terranix.org/) - Terranix guides and examples
