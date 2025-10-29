# AWS Infrastructure with Terranix

Comprehensive guide to the modular AWS infrastructure setup using Terranix (Terraform configurations in Nix).

---

## Overview

This repository provides a **layered, modular AWS infrastructure** managed entirely through Nix using [Terranix](https://terranix.org/). The infrastructure is organized into composable modules that can be deployed independently with separate Terraform state files.

### Key Features

- **Declarative Infrastructure**: Define AWS resources using Nix expressions
- **Layered Architecture**: Foundation, shared resources, and service-specific modules
- **Independent State Management**: Each layer has its own Terraform state file
- **Remote State References**: Modules communicate via Terraform remote state
- **Built-in SOPS Support**: KMS-based secrets encryption for EC2 instances
- **Multi-Platform Builds**: Works on both Linux (x86_64/aarch64) and macOS (aarch64)

### Supported Resources

**Foundation Layer**:
- VPC with public and private subnets
- Internet Gateway and routing
- DNS (Route 53 hosted zones)

**Shared Layer**:
- KMS keys for SOPS encryption
- S3 buckets for artifacts and AMI storage
- ECR repositories for Docker images

**Services**:
- NixOS Builder (dedicated remote builder EC2 instance)
- Matrix Homeserver (Synapse with PostgreSQL)
- Cross-account IAM roles (partner integrations)

---

## Architecture

### Layered Design

The infrastructure follows a three-tier architecture:

```
┌─────────────────────────────────────────────────────────┐
│                   Service Layer                         │
│  (builder-stack, matrix-stack, partners-stack)          │
│  - EC2 instances, security groups, IAM roles            │
│  - Service-specific DNS records                         │
└─────────────────┬───────────────────────────────────────┘
                  │ References via remote state
┌─────────────────▼───────────────────────────────────────┐
│                   Shared Layer                          │
│  (kms, s3-artifacts)                                    │
│  - KMS keys for SOPS                                    │
│  - S3 buckets, ECR repositories                         │
└─────────────────┬───────────────────────────────────────┘
                  │ References via remote state
┌─────────────────▼───────────────────────────────────────┐
│                 Foundation Layer                        │
│  (networking, dns)                                      │
│  - VPC, subnets, internet gateway                       │
│  - Route 53 hosted zones                                │
└─────────────────────────────────────────────────────────┘
```

### Module Organization

Infrastructure modules are located in `nix/infra/aws/`:

```
nix/infra/aws/
├── foundation/
│   ├── networking.nix       # VPC, subnets, routing
│   └── dns.nix              # Route 53 hosted zones
├── shared/
│   ├── kms.nix              # KMS keys for SOPS
│   └── s3-artifacts.nix     # S3 buckets, ECR
├── services/
│   ├── builder/
│   │   ├── iam.nix          # Builder IAM role & policies
│   │   ├── security-group.nix
│   │   └── compute.nix      # EC2 instance, EIP, CloudWatch
│   ├── matrix/
│   │   ├── iam.nix          # Matrix IAM role & policies
│   │   ├── security-group.nix
│   │   ├── compute.nix      # EC2 instance, EIP
│   │   └── dns.nix          # Route 53 records
│   └── cross-account/
│       └── flashbotsx-role.nix  # Partner cross-account access
└── compositions/
    ├── foundation-only.nix  # Just networking (no DNS)
    ├── shared-only.nix      # Just KMS (no S3)
    ├── builder-stack.nix    # Complete builder service
    ├── matrix-stack.nix     # Complete Matrix service
    ├── partners-stack.nix   # Partner integrations
    └── production.nix       # All stacks (reference only)
```

### State Management

Each infrastructure layer uses a separate Terraform state file in the `wikigen-terraform-state` S3 bucket:

| Layer | State File | Description |
|-------|-----------|-------------|
| Foundation Network | `foundation/network.tfstate` | VPC, subnets, routing |
| Foundation DNS | `foundation/dns.tfstate` | Route 53 zones |
| Shared KMS | `shared/kms.tfstate` | KMS keys |
| Shared S3 | `shared/s3.tfstate` | S3 buckets, ECR |
| Builder Service | `services/builder/main.tfstate` | Builder EC2 stack |
| Matrix Service | `services/matrix/main.tfstate` | Matrix EC2 stack |
| Partners | `services/partners/main.tfstate` | Cross-account roles |

---

## Foundation Layer

### Networking Module

**Location**: `nix/infra/aws/foundation/networking.nix`

Creates core VPC infrastructure:

**Resources Created**:
- VPC with configurable CIDR (default: `10.0.0.0/16`)
- 2 public subnets (default: `10.0.1.0/24`, `10.0.2.0/24`)
- 2 private subnets (default: `10.0.10.0/24`, `10.0.11.0/24`)
- Internet Gateway for public subnet internet access
- Public route table with internet gateway route
- Route table associations for subnets

**Configurable Variables**:
```nix
{
  vpc_cidr = "10.0.0.0/16";
  public_subnet_cidrs = [ "10.0.1.0/24" "10.0.2.0/24" ];
  private_subnet_cidrs = [ "10.0.10.0/24" "10.0.11.0/24" ];
}
```

**Outputs** (available via remote state):
```
vpc_id                  # VPC resource ID
vpc_cidr                # VPC CIDR block
public_subnet_ids       # List of public subnet IDs
private_subnet_ids      # List of private subnet IDs
internet_gateway_id     # Internet gateway ID
public_route_table_id   # Public route table ID
```

**Default Tags**:
- `Environment: production`
- `ManagedBy: terraform`
- `Owner: wikigen`
- `Layer: foundation`

### DNS Module

**Location**: `nix/infra/aws/foundation/dns.nix`

Manages Route 53 hosted zones for domain DNS.

**Resources Created** (when configured):
- Route 53 hosted zone for primary domain
- Optional DNSSEC signing

**Configurable Variables**:
```nix
{
  primary_domain = "example.com";  # Your domain
  enable_dnssec = false;           # Enable DNSSEC
}
```

**Outputs** (available via remote state):
```
primary_zone_id          # Hosted zone ID
primary_zone_name_servers # NS records for domain registrar
```

**Note**: This module is currently commented out. Uncomment resources when you have a domain to manage.

---

## Shared Layer

### KMS Module

**Location**: `nix/infra/aws/shared/kms.nix`

Manages KMS encryption keys for SOPS secrets on EC2 instances.

**Resources Created**:
- Symmetric KMS key with automatic rotation
- Key alias: `alias/sops-nix-builder`
- Key policy allowing root account and CloudWatch Logs

**Features**:
- **Automatic Key Rotation**: Enabled by default
- **Deletion Protection**: 10-day deletion window
- **IAM Integration**: Services grant themselves decrypt access via their IAM policies
- **CloudWatch Logs Encryption**: Supports log encryption

**Key Policy**:
- Root account full access (for key management)
- CloudWatch Logs service access (for encrypted logs)
- Individual services must add decrypt permissions via their IAM roles

**Outputs** (available via remote state):
```
kms_key_id       # Key ID
kms_key_arn      # Full ARN (use in .sops.yaml and IAM policies)
kms_alias_arn    # Alias ARN
```

**Usage in SOPS**:
```yaml
# .sops.yaml
creation_rules:
  - path_regex: ec2-secrets\.yaml$
    kms: 'arn:aws:kms:us-west-2:ACCOUNT_ID:key/KEY_ID'
```

### S3 Artifacts Module

**Location**: `nix/infra/aws/shared/s3-artifacts.nix`

Manages S3 buckets and ECR repositories for artifacts.

**Resources Created**:

1. **S3 Bucket** (`wikigen-artifacts`):
   - Versioning enabled
   - Server-side encryption (AES256)
   - Public access blocked
   - Stores AMI images and build artifacts

2. **ECR Repository** (`wikigen/app`):
   - Docker image scanning on push
   - Mutable image tags
   - Lifecycle policy (keeps last 10 images)

**Outputs** (available via remote state):
```
artifacts_bucket_name    # S3 bucket name
artifacts_bucket_arn     # S3 bucket ARN
ecr_repository_url       # ECR repository URL
ecr_repository_arn       # ECR repository ARN
```

---

## Service Layer

### Builder Service

**Purpose**: Dedicated NixOS EC2 instance for remote Nix builds.

**Modules**:
- `nix/infra/aws/services/builder/iam.nix` - IAM role and policies
- `nix/infra/aws/services/builder/security-group.nix` - Network security
- `nix/infra/aws/services/builder/compute.nix` - EC2 instance

**Composition**: `nix/infra/aws/compositions/builder-stack.nix`

#### IAM Role Features

**Permissions**:
- **KMS Decrypt**: Access to shared KMS key for SOPS secrets
- **CloudWatch Logs**: Write logs to `/aws/ec2/nixos-builder`
- **SSM**: Systems Manager access for debugging

**Resources**:
- IAM role: `nixos-builder-role`
- Instance profile: `nixos-builder-profile`

**Outputs**:
```
builder_iam_role_arn           # IAM role ARN
builder_instance_profile_name  # Instance profile name
```

#### Security Group Features

**Ingress Rules**:
- Port 22 (SSH): Administrative access
- Port 5000 (nix-serve): Nix binary cache access

**Egress Rules**:
- All outbound traffic allowed

**Configurable Variables**:
```nix
{
  allowed_ssh_cidrs = ["0.0.0.0/0"];  # Restrict to your IP
}
```

**Outputs**:
```
builder_security_group_id  # Security group ID
```

#### Compute Resources

**Resources Created**:
- EC2 instance (default: `t3.large` - 2 vCPU, 8GB RAM)
- Elastic IP (static public IP)
- EIP association
- SSH key pair
- CloudWatch log group (14-day retention, KMS encrypted)

**Configurable Variables**:
```nix
{
  builder_instance_type = "t3.large";
  builder_volume_size = 100;           # GB (for /nix/store)
  builder_ami_id = "ami-xxxxx";        # Built with .#ec2-builder-image
  builder_ssh_public_key = "ssh-ed25519 ...";
}
```

**Features**:
- **100GB root volume** (gp3 SSD, encrypted)
- **IMDSv2 required** (security best practice)
- **Detailed monitoring** enabled
- **User data script**: Adds SSH key to admin user
- **Lifecycle**: Ignores AMI changes (prevents accidental recreation)

**Outputs**:
```
builder_instance_id   # EC2 instance ID
builder_public_ip     # Elastic IP address (use for SSH)
builder_private_ip    # Private IP within VPC
```

### Matrix Service

**Purpose**: Matrix homeserver (Synapse) with PostgreSQL and TURN server.

**Modules**:
- `nix/infra/aws/services/matrix/iam.nix` - IAM role and policies
- `nix/infra/aws/services/matrix/security-group.nix` - Network security
- `nix/infra/aws/services/matrix/compute.nix` - EC2 instance
- `nix/infra/aws/services/matrix/dns.nix` - Route 53 records

**Composition**: `nix/infra/aws/compositions/matrix-stack.nix`

#### IAM Role Features

Identical structure to builder, but scoped for Matrix:
- KMS decrypt for SOPS secrets
- CloudWatch Logs write to `/aws/ec2/matrix-server`
- SSM access for debugging

**Resources**:
- IAM role: `matrix-server-role`
- Instance profile: `matrix-server-profile`

#### Security Group Features

**Ingress Rules**:
- Port 22 (SSH): Administrative access
- Port 80 (HTTP): ACME challenge and nginx
- Port 443 (HTTPS): Matrix APIs and federation
- Port 3478 (UDP): TURN for voice/video
- Port 5349 (TCP/UDP): TURNS (TLS-encrypted TURN)
- Ports 49152-65535 (UDP): TURN relay ports for WebRTC media

**Egress Rules**:
- All outbound traffic allowed

**Outputs**:
```
matrix_security_group_id  # Security group ID
```

#### Compute Resources

**Resources Created**:
- EC2 instance (default: `t3.medium` - 2 vCPU, 4GB RAM)
- Elastic IP
- EIP association
- Optional SSH key pair
- CloudWatch log group (30-day retention, KMS encrypted)

**Configurable Variables**:
```nix
{
  matrix_instance_type = "t3.medium";
  matrix_volume_size = 50;              # GB (Matrix + PostgreSQL + media)
  matrix_ami_id = "ami-xxxxx";          # Built with .#ec2-matrix-image
  matrix_ssh_public_key = "ssh-ed25519 ...";  # Optional
}
```

**Features**:
- **50GB root volume** (gp3 SSD, encrypted)
- **IMDSv2 required**
- **Detailed monitoring** enabled
- **Lifecycle**: Ignores AMI changes

**Outputs**:
```
matrix_instance_id   # EC2 instance ID
matrix_public_ip     # Elastic IP address
matrix_private_ip    # Private IP within VPC
```

#### DNS Features

**Resources Created** (when zone ID provided):
- A record for `matrix.${domain}` → Matrix server IP
- A record for `turn.${domain}` → TURN server IP

**Configurable Variables**:
```nix
{
  matrix_domain = "example.com";
  matrix_zone_id = "Z1234567890ABC";  # Route 53 zone ID (empty = skip DNS)
}
```

**Outputs**:
```
matrix_fqdn  # matrix.example.com
turn_fqdn    # turn.example.com
```

### Cross-Account Services

#### Flashbotsx Partner Role

**Location**: `nix/infra/aws/services/cross-account/flashbotsx-role.nix`

Provides cross-account S3 bucket access to external partners.

**Resources Created**:
- Cross-account IAM role with ExternalID protection
- Scoped IAM policy for S3 bucket operations
- Policy attachment

**Features**:
- **Prefix-based access**: Only buckets matching `partner-flashbotsx-*`
- **Region restriction**: Buckets must be in `us-west-2`
- **BucketOwnerEnforced**: Prevents ACL confusion
- **ExternalID protection**: Prevents confused deputy attacks
- **Scoped permissions**: Create, list, read, write, delete objects

**Configurable Variables**:
```nix
{
  flashbotsx_account_id = "545009857598";
  flashbotsx_external_id = "SECRET_SHARED_TOKEN";  # Sensitive
  flashbotsx_bucket_prefix = "partner-flashbotsx-";
  allowed_region = "us-west-2";
}
```

**Outputs**:
```
flashbotsx_role_arn            # ARN for assume-role
flashbotsx_bucket_prefix       # Allowed bucket prefix
flashbotsx_assume_role_command # Example assume-role command
```

**S3 Permissions**:
- Bucket creation (with constraints)
- Bucket configuration (encryption, versioning, ownership, public access block)
- Bucket listing and metadata
- Object read/write/delete
- Multipart upload operations

---

## Helper Library

### Remote State Functions

**Location**: `nix/infra/lib/remote-state.nix`

Provides helper functions for cross-module references.

**Available Helpers**:

```nix
# General remote state reference
mkRemoteState = { name, key, bucket?, region? }: ...

# Pre-configured references
useFoundationNetwork  # References foundation/network.tfstate
useFoundationDNS      # References foundation/dns.tfstate
useSharedKMS          # References shared/kms.tfstate
useSharedS3           # References shared/s3.tfstate

# Helper for VPC outputs
vpcOutputs = remoteStateName: {
  vpc_id = "${data.terraform_remote_state.${remoteStateName}.outputs.vpc_id}";
  public_subnet_ids = "...";
  private_subnet_ids = "...";
}
```

**Example Usage**:
```nix
# In a service module
let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [
    remoteState.useFoundationNetwork
    remoteState.useSharedKMS
  ];

  # Now you can reference outputs like:
  # ${data.terraform_remote_state.network.outputs.vpc_id}
  # ${data.terraform_remote_state.kms.outputs.kms_key_arn}
}
```

### Standard Tagging

```nix
mkTags = { name, service?, environment?, ... }:
  {
    Name = name;
    Environment = environment;  # default: production
    ManagedBy = "terraform";
    Owner = "wikigen";
    Service = service;  # optional
  } // customAttrs;
```

### S3 Backend Helper

```nix
mkS3Backend = { key, bucket?, region? }:
  {
    terraform.backend.s3 = {
      bucket = bucket;  # default: wikigen-terraform-state
      key = key;
      region = region;  # default: us-west-2
      encrypt = true;
      use_lockfile = true;  # Terraform 1.10+ native locking
    };
  };
```

---

## Building AMIs

The infrastructure expects pre-built AMIs. Build them using nixos-generators:

```bash
# Build NixOS Builder AMI (x86_64)
nix build .#ec2-builder-image

# Build Matrix AMI (x86_64)
nix build .#ec2-matrix-image

# Result is a tarball containing the AMI
ls -lh result/
```

Upload to AWS and import as AMI:

```bash
# Upload to S3
aws s3 cp result/nixos-*.vhd s3://wikigen-artifacts/amis/

# Import as AMI
aws ec2 import-snapshot \
  --disk-container "Format=VHD,UserBucket={S3Bucket=wikigen-artifacts,S3Key=amis/nixos-*.vhd}"

# Create AMI from snapshot
aws ec2 register-image \
  --name "nixos-builder-$(date +%Y%m%d)" \
  --architecture x86_64 \
  --root-device-name /dev/xvda \
  --block-device-mappings "DeviceName=/dev/xvda,Ebs={SnapshotId=snap-xxxxx}"
```

---

## Deployment Workflow

### 1. Deploy Foundation Layer

```bash
# Build networking infrastructure config
nix build .#tf-aws-foundation-network

# Navigate to result
cd result

# Initialize Terraform
terraform init

# Review plan
terraform plan

# Apply (creates VPC, subnets, routing)
terraform apply

# Note the VPC ID and subnet IDs from outputs
terraform output
```

**Optional: Deploy DNS** (if you have a domain):

```bash
# Build DNS infrastructure config
nix build .#tf-aws-foundation-dns

cd result
terraform init

# Edit terraform.tfvars to set your domain
echo 'primary_domain = "example.com"' > terraform.tfvars

terraform plan
terraform apply
```

### 2. Deploy Shared Resources

```bash
# Deploy KMS
nix build .#tf-aws-shared-kms
cd result
terraform init
terraform apply

# Note the KMS key ARN
export KMS_KEY_ARN=$(terraform output -raw kms_key_arn)

# Deploy S3 (separate state)
nix build .#tf-aws-shared-s3
cd result
terraform init
terraform apply
```

### 3. Deploy Services

#### Deploy Builder

```bash
# Build the builder stack
nix build .#tf-aws-builder-stack

cd result
terraform init

# Create terraform.tfvars with your AMI ID and SSH key
cat > terraform.tfvars <<EOF
builder_ami_id = "ami-xxxxx"
builder_ssh_public_key = "ssh-ed25519 AAAA..."
allowed_ssh_cidrs = ["YOUR_IP/32"]
EOF

terraform plan
terraform apply

# Get builder IP
terraform output builder_public_ip
```

#### Deploy Matrix

```bash
# Build the matrix stack
nix build .#tf-aws-matrix-stack

cd result
terraform init

# Create terraform.tfvars
cat > terraform.tfvars <<EOF
matrix_ami_id = "ami-xxxxx"
matrix_ssh_public_key = "ssh-ed25519 AAAA..."
matrix_domain = "example.com"
matrix_zone_id = "Z1234567890ABC"
EOF

terraform plan
terraform apply

# Get Matrix IP
terraform output matrix_public_ip
```

#### Deploy Partner Access

```bash
# Build partners stack
nix build .#tf-aws-partners-stack

cd result
terraform init

# Create terraform.tfvars with external ID
cat > terraform.tfvars <<EOF
flashbotsx_external_id = "SECRET_TOKEN"
EOF

terraform plan
terraform apply

# Share role ARN with partner
terraform output flashbotsx_role_arn
```

---

## Adding New Services

### Step 1: Create Service Modules

Create a new directory under `nix/infra/aws/services/`:

```nix
# nix/infra/aws/services/myservice/iam.nix
{ lib, ... }:
let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [ remoteState.useSharedKMS ];

  resource.aws_iam_role.myservice = {
    name = "myservice-role";
    assume_role_policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [{
        Effect = "Allow";
        Principal.Service = "ec2.amazonaws.com";
        Action = "sts:AssumeRole";
      }];
    };
  };

  resource.aws_iam_instance_profile.myservice = {
    name = "myservice-profile";
    role = "\${aws_iam_role.myservice.name}";
  };

  output.myservice_instance_profile_name = {
    value = "\${aws_iam_instance_profile.myservice.name}";
  };
}
```

```nix
# nix/infra/aws/services/myservice/security-group.nix
{ lib, ... }:
let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [ remoteState.useFoundationNetwork ];

  resource.aws_security_group.myservice = {
    name = "myservice-sg";
    vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";
  };

  resource.aws_security_group_rule.myservice_http = {
    type = "ingress";
    from_port = 80;
    to_port = 80;
    protocol = "tcp";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.myservice.id}";
  };

  output.myservice_security_group_id = {
    value = "\${aws_security_group.myservice.id}";
  };
}
```

```nix
# nix/infra/aws/services/myservice/compute.nix
{ lib, ... }:
let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [
    remoteState.useFoundationNetwork
    remoteState.useSharedKMS
  ];

  variable.myservice_ami_id = {
    type = "string";
    description = "AMI ID for myservice";
  };

  resource.aws_instance.myservice = {
    ami = "\${var.myservice_ami_id}";
    instance_type = "t3.small";
    iam_instance_profile = "\${aws_iam_instance_profile.myservice.name}";
    vpc_security_group_ids = ["\${aws_security_group.myservice.id}"];
    subnet_id = "\${data.terraform_remote_state.network.outputs.public_subnet_ids[0]}";
  };

  output.myservice_instance_id = {
    value = "\${aws_instance.myservice.id}";
  };
}
```

### Step 2: Create Composition

```nix
# nix/infra/aws/compositions/myservice-stack.nix
{ lib, ... }:
{
  imports = [
    ../services/myservice/iam.nix
    ../services/myservice/security-group.nix
    ../services/myservice/compute.nix
  ];

  terraform = {
    required_version = ">= 1.10.0";
    required_providers.aws = {
      source = "hashicorp/aws";
      version = "~> 5.0";
    };

    backend.s3 = {
      bucket = "wikigen-terraform-state";
      key = "services/myservice/main.tfstate";
      region = "us-west-2";
      encrypt = true;
      use_lockfile = true;
    };
  };

  provider.aws = {
    region = "us-west-2";
    default_tags.tags = {
      Environment = "production";
      ManagedBy = "terraform";
      Owner = "wikigen";
      Service = "myservice";
    };
  };
}
```

### Step 3: Register in Flake

```nix
# flake.nix (add to packages section)
packages.x86_64-linux.tf-aws-myservice-stack = terranix.lib.terranixConfiguration {
  system = "x86_64-linux";
  modules = [ ./nix/infra/aws/compositions/myservice-stack.nix ];
};

packages.aarch64-darwin.tf-aws-myservice-stack = terranix.lib.terranixConfiguration {
  system = "aarch64-darwin";
  modules = [ ./nix/infra/aws/compositions/myservice-stack.nix ];
};
```

### Step 4: Deploy

```bash
nix build .#tf-aws-myservice-stack
cd result
terraform init
terraform apply
```

---

## Extending Existing Services

### Add a New Port to Security Group

```nix
# In the service's security-group.nix
resource.aws_security_group_rule.myservice_custom_port = {
  type = "ingress";
  from_port = 8080;
  to_port = 8080;
  protocol = "tcp";
  cidr_blocks = ["0.0.0.0/0"];
  security_group_id = "\${aws_security_group.myservice.id}";
  description = "Custom application port";
};
```

### Add IAM Permissions

```nix
# In the service's iam.nix
resource.aws_iam_role_policy.myservice_s3_access = {
  name = "myservice-s3-access";
  role = "\${aws_iam_role.myservice.id}";

  policy = builtins.toJSON {
    Version = "2012-10-17";
    Statement = [{
      Effect = "Allow";
      Action = ["s3:GetObject", "s3:PutObject"];
      Resource = "\${data.terraform_remote_state.s3.outputs.artifacts_bucket_arn}/*";
    }];
  };
};
```

### Add CloudWatch Dashboard

```nix
# In the service's compute.nix
resource.aws_cloudwatch_dashboard.myservice = {
  dashboard_name = "myservice-dashboard";
  dashboard_body = builtins.toJSON {
    widgets = [{
      type = "metric";
      properties = {
        metrics = [
          ["AWS/EC2", "CPUUtilization", { stat = "Average" }]
        ];
        region = "us-west-2";
      };
    }];
  };
};
```

---

## Best Practices

### Security

1. **Restrict SSH Access**: Use `allowed_ssh_cidrs` to limit SSH to your IP
2. **Enable IMDSv2**: Already enforced in all compute modules
3. **Encrypt at Rest**: All EBS volumes and CloudWatch logs are encrypted
4. **KMS Key Rotation**: Enabled by default on all KMS keys
5. **Public Access Blocking**: Enabled on all S3 buckets

### Cost Optimization

1. **Right-size Instances**: Start with smaller instances, scale up as needed
2. **Use Spot Instances**: Consider for non-critical workloads
3. **Enable CloudWatch Detailed Monitoring**: Only when debugging
4. **Set Log Retention**: Configured (14-30 days) to avoid unbounded costs
5. **ECR Lifecycle Policies**: Automatically deletes old images

### Reliability

1. **Use Elastic IPs**: Static IPs survive instance replacements
2. **Separate State Files**: Reduces blast radius of Terraform changes
3. **Lifecycle Ignore AMI**: Prevents accidental instance recreation
4. **Remote State Locking**: Terraform 1.10+ S3 native locking enabled

### Maintainability

1. **Modular Design**: Each concern (IAM, SG, compute) in separate file
2. **Remote State References**: Services reference foundation/shared outputs
3. **Consistent Naming**: Use service name prefix for all resources
4. **Comprehensive Outputs**: Export all IDs and ARNs for downstream use
5. **Default Tags**: Automatically applied to all resources

---

## Troubleshooting

### Remote State Errors

**Error**: `Error reading remote state: AccessDenied`

**Solution**: Ensure the S3 state bucket exists and you have permissions:
```bash
aws s3 ls s3://wikigen-terraform-state/
```

### KMS Decrypt Failures

**Error**: Instance can't decrypt SOPS secrets

**Solution**: Verify IAM role has KMS decrypt permission:
```bash
# Check the IAM policy
aws iam get-role-policy \
  --role-name nixos-builder-role \
  --policy-name nixos-builder-kms-decrypt
```

### VPC Reference Errors

**Error**: `data.terraform_remote_state.network.outputs.vpc_id not found`

**Solution**: Deploy foundation layer first:
```bash
nix build .#tf-aws-foundation-network
cd result && terraform init && terraform apply
```

### AMI Not Found

**Error**: `InvalidAMIID.NotFound`

**Solution**: Build and import the AMI first, then update `terraform.tfvars`:
```bash
# Build AMI
nix build .#ec2-builder-image

# Upload and import to AWS
# ... (see "Building AMIs" section)

# Update tfvars
echo 'builder_ami_id = "ami-xxxxx"' >> terraform.tfvars
```

---

## Migration from Legacy Configuration

The repository includes legacy monolithic configurations (`nix/infra/aws.nix`, `nix/infra/aws-builder.nix`) for backward compatibility. Migrate to the modular structure:

### Old Way
```bash
nix build .#tf-aws
cd result && terraform apply  # Single state file
```

### New Way
```bash
# Deploy in layers
nix build .#tf-aws-foundation-network
cd result && terraform apply

nix build .#tf-aws-shared-kms
cd result && terraform apply

nix build .#tf-aws-builder-stack
cd result && terraform apply
```

**Benefits**:
- Independent deployments (faster iteration)
- Reduced blast radius (changes scoped to one layer)
- Better state management (smaller state files)
- Easier testing (deploy foundation once, iterate on services)

---

## Next Steps

- **[Builder Deployment Guide](./builder.md)** - Deploy remote Nix builder
- **[Matrix Deployment Guide](./terraform-matrix.md)** - Deploy Matrix homeserver
- **[SOPS Secrets Management](../secrets-management/sops.md)** - KMS-based secrets
- **[Cloud Base Modules](../../architecture/structure.md#cloud-modules)** - EC2/GCE base configs

---

## External References

- [Terranix Documentation](https://terranix.org/)
- [Terraform AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [AWS Well-Architected Framework](https://aws.amazon.com/architecture/well-architected/)
- [Terraform Best Practices](https://www.terraform-best-practices.com/)
