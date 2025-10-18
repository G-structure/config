# Terranix Infrastructure Organization

This directory contains modular Terraform infrastructure defined using [Terranix](https://terranix.org/), organized following the "Terraservices" pattern for scalability and isolation.

## Architecture Overview

### Layered Structure

```
nix/infra/
├── aws/
│   ├── foundation/      # Layer 1: Core networking (rarely changes)
│   ├── shared/          # Layer 2: Cross-service resources
│   ├── services/        # Layer 3: Service-specific infrastructure
│   └── compositions/    # Layer 4: Deployment scenarios
├── common/              # Provider-agnostic modules
└── lib/                 # Helper functions and patterns
```

### Design Principles

1. **Isolated State Files**: Each composition has its own Terraform state file
2. **Blast Radius Containment**: Changes to one service don't affect others
3. **Remote State Linking**: Components reference each other via `terraform_remote_state`
4. **Terranix Composition**: Leverage NixOS module system for infrastructure code
5. **Update Cadence Flexibility**: Different layers update at different frequencies

## State File Mapping

| State File Key | Contains | Update Frequency | Dependencies |
|----------------|----------|------------------|--------------|
| `foundation/network.tfstate` | VPC, subnets, IGW, NAT gateways, route tables | Once (rarely) | None |
| `foundation/dns.tfstate` | Route 53 hosted zones | Rarely | None |
| `shared/kms.tfstate` | KMS keys for SOPS and encryption | Rarely | None |
| `shared/s3.tfstate` | S3 buckets (artifacts, AMIs), ECR | Occasionally | None |
| `services/builder/main.tfstate` | Builder EC2, IAM role, security groups | Weekly | foundation/network |
| `services/matrix/main.tfstate` | Matrix EC2, security groups, DNS records | As needed | foundation/network, foundation/dns |
| `services/partners/main.tfstate` | Cross-account IAM roles (flashbotsx, etc.) | Per partner | None |

## Layer Descriptions

### Layer 1: Foundation (`aws/foundation/`)

Core networking and DNS infrastructure. Changes rarely; usually one-time setup.

- **`networking.nix`**: VPC, subnets (public/private), IGW, NAT gateways, route tables
- **`dns.nix`**: Route 53 hosted zones for domain management

**State file**: `foundation/network.tfstate`, `foundation/dns.tfstate`

### Layer 2: Shared Resources (`aws/shared/`)

Resources used by multiple services. Updated occasionally.

- **`kms.nix`**: KMS keys for SOPS secrets encryption
- **`s3-artifacts.nix`**: S3 buckets for AMI storage, build artifacts
- **`security.nix`**: Base security groups and NACLs
- **`ecr.nix`**: Elastic Container Registry for Docker images

**State file**: `shared/kms.tfstate`, `shared/s3.tfstate`

### Layer 3: Services (`aws/services/`)

Service-specific infrastructure modules. Each service is independently deployable.

#### Builder Service (`services/builder/`)
- **`compute.nix`**: EC2 instance, Elastic IP, volumes
- **`iam.nix`**: IAM roles and policies for builder instance
- **`security-group.nix`**: SSH and Nix binary cache ports

**State file**: `services/builder/main.tfstate`

#### Matrix Service (`services/matrix/`)
- **`compute.nix`**: EC2 instance for Matrix homeserver
- **`security-group.nix`**: HTTP/HTTPS, TURN ports (3478, 5349), relay ports (49152-65535)
- **`dns.nix`**: Route 53 records (matrix.*, turn.*)
- **`iam.nix`**: Instance IAM role (KMS decrypt, CloudWatch)

**State file**: `services/matrix/main.tfstate`

#### Cross-Account Access (`services/cross-account/`)
- **`flashbotsx-role.nix`**: IAM role for flashbotsx with S3 bucket creation (prefix: `partner-flashbotsx-*`)
- **Future**: Additional partner roles

**State file**: `services/partners/main.tfstate`

### Layer 4: Compositions (`aws/compositions/`)

Deployment scenarios that compose multiple layers.

- **`foundation-only.nix`**: Network + DNS (one-time setup)
- **`builder-stack.nix`**: Foundation + Shared + Builder
- **`matrix-stack.nix`**: Foundation + Shared + Matrix
- **`partners-stack.nix`**: Cross-account partner access
- **`production.nix`**: All services (for reference/full migration)

## Flake Outputs

Build terranix configurations:

```bash
# Foundation layer
nix build .#tf-aws-foundation          # VPC/networking (shortcut for foundation-network)
nix build .#tf-aws-foundation-network  # Explicit: VPC, subnets, IGW, routes
nix build .#tf-aws-foundation-dns      # Separate: Route 53 hosted zones

# Shared resources
nix build .#tf-aws-shared              # KMS keys (shortcut for shared-kms)
nix build .#tf-aws-shared-kms          # Explicit: KMS keys for SOPS
nix build .#tf-aws-shared-s3           # Separate: S3 buckets, ECR

# Service stacks (recommended - modular, separate state files)
nix build .#tf-aws-builder-stack       # Builder service (IAM + SG + EC2)
nix build .#tf-aws-matrix-stack        # Matrix homeserver (IAM + SG + EC2 + DNS)
nix build .#tf-aws-partners-stack      # Cross-account partner access

# Legacy monolithic configs (backward compatibility)
nix build .#tf-aws-builder             # Old builder config
nix build .#tf-aws                     # Old base AWS config
```

**Note:** Foundation and shared "combined" packages are shortcuts that deploy the most critical component. For complete setup, deploy individual modules separately (each has its own state file).

## Deployment Workflows

### Initial Setup (One-Time)

```bash
# 1. Deploy foundation networking (VPC, subnets, IGW)
nix build .#tf-aws-foundation-network
cd result
terraform init && terraform apply
cd ..

# 2. (Optional) Deploy DNS if you have a domain
nix build .#tf-aws-foundation-dns
cd result
terraform init && terraform apply
cd ..

# 3. Deploy shared KMS keys (for SOPS encryption)
nix build .#tf-aws-shared-kms
cd result
terraform init && terraform apply
cd ..

# 4. Deploy shared S3 buckets (for AMI storage)
nix build .#tf-aws-shared-s3
cd result
terraform init && terraform apply
cd ..

# Shortcuts (deploy just the core components):
# nix build .#tf-aws-foundation  # → foundation-network
# nix build .#tf-aws-shared      # → shared-kms
```

### Deploy Individual Services

#### Builder Service

```bash
# Build AMI (if needed)
nix build .#packages.x86_64-linux.ec2-builder-image

# Deploy infrastructure
nix build .#tf-aws-builder --out-link terraform-builder/config
cd terraform-builder
cp -L config config.tf.json
terraform init
terraform apply -var="builder_ami_id=ami-xxxxx"
```

#### Matrix Service

```bash
# Build AMI (if needed)
nix build .#packages.x86_64-linux.ec2-matrix-image

# Deploy infrastructure
nix build .#tf-aws-matrix --out-link terraform-matrix/config
cd terraform-matrix
cp -L config config.tf.json
terraform init
terraform apply -var="matrix_ami_id=ami-xxxxx" -var="matrix_domain=example.com"
```

#### Partner Access (Flashbotsx)

```bash
nix build .#tf-aws-partners-stack --out-link terraform-partners/config
cd terraform-partners
cp -L config config.tf.json
terraform init
# Flashbotsx account ID (545009857598) is set as default
# Only need to provide external ID
terraform apply -var="flashbotsx_external_id=YOUR_SECRET_EXTERNAL_ID"

# Or override account ID if needed:
# terraform apply \
#   -var="flashbotsx_account_id=545009857598" \
#   -var="flashbotsx_external_id=YOUR_SECRET_EXTERNAL_ID"
```

**Share with flashbotsx after deployment:**
```bash
# Get the role ARN
terraform output flashbotsx_role_arn

# They assume the role with:
aws sts assume-role \
  --role-arn arn:aws:iam::YOUR_ACCOUNT:role/FlashbotsXS3Creator \
  --role-session-name flashbotsx-session \
  --external-id YOUR_SECRET_EXTERNAL_ID

# Then create buckets with prefix partner-flashbotsx-*
aws s3api create-bucket \
  --bucket partner-flashbotsx-logs \
  --region us-west-2 \
  --create-bucket-configuration LocationConstraint=us-west-2 \
  --object-ownership BucketOwnerEnforced
```

### Update Existing Service (No AMI Rebuild)

```bash
# Update Matrix security groups (example)
nix build .#tf-aws-matrix
cd terraform-matrix
cp -L config config.tf.json
terraform plan   # Review changes
terraform apply
```

### Update with New AMI

```bash
# Rebuild AMI
nix build .#packages.x86_64-linux.ec2-matrix-image

# Upload to S3, register as AMI (see scripts/deploy-builder.sh for reference)
aws ec2 import-snapshot ...

# Update Terraform with new AMI ID
cd terraform-matrix
terraform apply -var="matrix_ami_id=ami-NEW_AMI"
```

## Remote State References

Modules use `terraform_remote_state` to reference other components:

```nix
# Example: Matrix service references foundation network
{ lib, ... }:
let
  remoteState = import ../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [ remoteState.useFoundationNetwork ];

  resource.aws_instance.matrix = {
    subnet_id = "\${data.terraform_remote_state.network.outputs.public_subnet_ids[0]}";
    # ...
  };
}
```

## Helper Library

The `lib/` directory provides reusable functions:

- **`remote-state.nix`**: Builders for remote state data sources
  - `useFoundationNetwork`: Reference VPC/subnets
  - `useSharedKMS`: Reference KMS keys
  - `mkRemoteState`: Custom remote state reference
- **`default.nix`**: Common patterns
  - `mkTags`: Standard AWS resource tagging
  - `mkS3Backend`: Backend configuration builder

## Common Operations

### List All State Files

```bash
aws s3 ls s3://wikigen-terraform-state/ --recursive
```

### View Outputs from Another Stack

```bash
cd terraform-builder
terraform output  # Shows builder outputs
```

### Destroy a Service (Keep Others Intact)

```bash
cd terraform-matrix
terraform destroy  # Only destroys Matrix, leaves Builder/Foundation
```

### Test Configuration Without Applying

```bash
nix build .#tf-aws-matrix
cd result
terraform init
terraform plan  # Dry-run
```

## Dependency Graph

```
┌─────────────────┐
│   Foundation    │
│  (VPC + DNS)    │
└────────┬────────┘
         │
         ├─────────────┬─────────────┬
         │             │             │
    ┌────▼───┐   ┌────▼───┐   ┌────▼────┐
    │ Shared │   │Builder │   │ Matrix  │
    │(KMS+S3)│   │Service │   │ Service │
    └────────┘   └────────┘   └─────────┘
                                      │
                               ┌──────▼──────┐
                               │   Partners  │
                               │(Cross-acct) │
                               └─────────────┘
```

## Migration Notes

- Existing `aws-builder.nix` remains functional during migration
- New structure is additive; doesn't break current deployments
- Can test new compositions independently before migrating existing services
- Backward compatible: keep `tf-aws-builder` working during transition

## Troubleshooting

### State Lock Issues

```bash
# Force unlock if needed (use with caution)
cd terraform-matrix
terraform force-unlock LOCK_ID
```

### Remote State Not Found

Ensure the referenced state file exists:
```bash
aws s3 ls s3://wikigen-terraform-state/foundation/network.tfstate
```

### AMI Not Available

Check AMI is registered in correct region:
```bash
aws ec2 describe-images --image-ids ami-xxxxx --region us-west-2
```

## Resources

- [Terranix Documentation](https://terranix.org/)
- [Terraform State Management](https://developer.hashicorp.com/terraform/language/state)
- [Remote State Data Source](https://developer.hashicorp.com/terraform/language/state/remote-state-data)
