# Fully Declarative Matrix Server Management

This document explains how to manage your Matrix server entirely through declarative configuration, without ever needing to SSH into the machine.

## Overview

The declarative Matrix configuration provides several management approaches:

1. **Pure NixOS Declarative** - Everything configured in Nix
2. **SOPS Secrets Integration** - Secure secrets management
3. **Cloud-init Bootstrap** - Dynamic configuration via Terraform
4. **Admin API Automation** - Programmatic server management
5. **Monitoring & Observability** - CloudWatch integration

## Configuration Management Options

### Option 1: Pure NixOS Declarative (Recommended)

**Best for:** Maximum reproducibility and GitOps workflows

All configuration is defined in Nix files and applied during build/deploy:

```nix
# hosts/ec2-matrix-declarative.nix
services.matrix = {
  domain = "example.com";

  initialUsers = [
    {
      name = "admin";
      password = config.sops.placeholder."matrix/admin_password";
      displayname = "Administrator";
      admin = true;
    }
  ];

  initialRooms = [
    {
      name = "General";
      topic = "General discussion";
      preset = "public_chat";
    }
  ];
};
```

**Pros:**
- Completely reproducible
- Version controlled
- No runtime dependencies
- Secrets managed via SOPS

**Cons:**
- Requires rebuild for changes
- Less flexible for dynamic environments

### Option 2: Cloud-init + Terraform Variables

**Best for:** Dynamic environments with Terraform-managed infrastructure

Configuration passed via Terraform variables and cloud-init:

```hcl
# terraform.tfvars
matrix_domain = "example.com"

matrix_initial_users = [
  {
    name     = "admin"
    password = var.admin_password  # From Terraform secrets
    admin    = true
  }
]
```

The configuration is injected via user-data and processed on first boot.

**Pros:**
- Dynamic configuration without rebuilds
- Integrates with existing Terraform workflows
- Can pull from external secret stores

**Cons:**
- Configuration happens at runtime
- Requires cloud-init support

### Option 3: Admin API Management

**Best for:** Ongoing management and automation

Use the Admin API for runtime management:

```bash
# Create user via Admin API
curl -X PUT \
  -H "Authorization: Bearer $ADMIN_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"password": "secure", "admin": true}' \
  https://matrix.example.com/_synapse/admin/v2/users/@newuser:example.com
```

**Pros:**
- No rebuilds needed
- Real-time changes
- Can be automated via scripts/CI

**Cons:**
- Requires admin token management
- Changes aren't in version control

### Option 4: Hybrid Approach (Most Flexible)

Combine all methods for maximum flexibility:

1. **Base configuration** in NixOS (domain, database, etc.)
2. **Secrets** via SOPS
3. **Initial setup** via systemd oneshot services
4. **Runtime management** via Admin API
5. **Monitoring** via CloudWatch

## Implementation Details

### Automated Admin User Creation

The system automatically creates an admin user on first boot:

1. **systemd service** waits for Synapse to start
2. **Registration script** uses shared secret to create admin
3. **Admin API** creates additional users/rooms
4. **Marker files** prevent re-running on reboot

### Secrets Management

SOPS provides encrypted secrets at rest:

```yaml
# matrix-secrets.yaml (encrypted)
matrix:
  admin_password: "ENC[AES256_GCM...]"
  registration_secret: "ENC[AES256_GCM...]"
```

Secrets are decrypted at runtime using:
- **Ledger GPG key** (local development)
- **AWS KMS** (production EC2)
- **Age keys** (CI/CD pipelines)

### Zero-SSH Management Tasks

All common tasks can be performed without SSH:

#### Create New User
```bash
# Via Terraform (rebuild)
matrix_initial_users = [
  { name = "alice", password = "...", admin = false }
]

# Via Admin API (runtime)
./scripts/matrix-admin.sh create-user alice
```

#### Update Configuration
```bash
# Update Nix configuration
vim hosts/ec2-matrix-declarative.nix
darwin-rebuild switch --flake .#ec2-matrix

# Deploy new AMI
REBUILD_AMI=1 ./scripts/deploy-matrix.sh
```

#### Monitor Server
- CloudWatch Dashboard: Automatic
- Prometheus metrics: `https://matrix.example.com/_synapse/metrics`
- Health check: `https://matrix.example.com/_health`

#### Backup/Restore
```bash
# Automated daily backups to S3
# Configured in systemd.timers.matrix-backup

# Restore from S3 (via user-data)
restore_from_backup = "s3://bucket/backup.sql.gz"
```

## Security Considerations

### SSH Access

Three security levels available:

1. **No SSH** - Completely disabled
   ```nix
   services.openssh.enable = false;
   ```

2. **Emergency Only** - Time-limited access
   ```nix
   # Auto-disable after 24 hours
   systemd.timers.disable-ssh = {
     OnBootSec = "24h";
     Unit = "sshd.service";
   };
   ```

3. **Restricted Admin** - Key-only, no forwarding
   ```nix
   services.openssh = {
     allowUsers = [ "admin" ];
     passwordAuthentication = false;
   };
   ```

### Secret Rotation

Automated secret rotation via systemd:

```nix
systemd.services.rotate-secrets = {
  # Monthly secret rotation
  serviceConfig.Type = "oneshot";
  script = ''
    # Generate new secrets
    # Update via Admin API
    # Notify administrators
  '';
};
```

## Monitoring & Alerting

### CloudWatch Integration

Automatic monitoring of:
- CPU, Memory, Disk usage
- Synapse process health
- Federation connectivity
- User registration rate
- Message throughput

### Health Checks

Multiple health check endpoints:

```nginx
/_health           # Basic up/down
/_matrix/client    # Client API health
/_synapse/metrics  # Prometheus metrics
```

### Alerting

CloudWatch alarms for:
- High CPU/Memory usage
- Disk space low
- Federation failures
- Certificate expiration

## Deployment Strategies

### Blue-Green Deployment

1. Build new AMI with updated configuration
2. Deploy to new instance
3. Test federation and services
4. Switch DNS
5. Terminate old instance

### Rolling Updates

1. Create new launch configuration
2. Update Auto Scaling Group
3. Let ASG perform rolling replacement
4. Zero-downtime updates

### Rollback

```bash
# Terraform state rollback
terraform apply -target=aws_instance.matrix -replace

# Nix generation rollback
nixos-rebuild switch --rollback
```

## Common Scenarios

### Add Monitoring Bot

```nix
services.matrix.initialUsers = [
  {
    name = "monitoring-bot";
    password = config.sops.placeholder."bots/monitoring";
    displayname = "Monitoring Bot";
    admin = false;
  }
];
```

### Enable Registration

```nix
services.matrix-synapse.settings = {
  enable_registration = true;
  registration_requires_token = true;
};
```

### Configure Federation Whitelist

```nix
services.matrix-synapse.settings = {
  federation_domain_whitelist = [
    "matrix.org"
    "element.io"
    "trusted-partner.com"
  ];
};
```

### Set Retention Policy

```nix
services.matrix-synapse.settings.retention = {
  enabled = true;
  default_policy = {
    min_lifetime = "1d";
    max_lifetime = "365d";
  };
};
```

## Troubleshooting

### Check Service Status (via monitoring)

- CloudWatch dashboard
- Prometheus metrics endpoint
- Health check endpoints

### View Logs (without SSH)

- CloudWatch Logs console
- Log aggregation service
- S3 log export

### Database Issues

- Automated backup/restore
- Read replicas for diagnostics
- Performance insights (RDS)

## Best Practices

1. **Always use SOPS** for secrets
2. **Test in staging** before production
3. **Monitor all changes** via CloudWatch
4. **Document everything** in version control
5. **Automate everything** possible
6. **Plan for failure** with backups/replicas

## Summary

The fully declarative Matrix configuration provides complete server management without SSH access through:

- **NixOS** for reproducible configuration
- **SOPS** for secure secrets
- **Systemd** for automation
- **Admin API** for runtime management
- **CloudWatch** for monitoring
- **Terraform** for infrastructure

This approach ensures your Matrix server is:
- **Secure** - No SSH attack surface
- **Reproducible** - Identical deployments
- **Automated** - No manual intervention
- **Observable** - Full monitoring
- **Maintainable** - GitOps workflow