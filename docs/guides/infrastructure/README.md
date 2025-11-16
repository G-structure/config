# Infrastructure Guides

Comprehensive guides for deploying and managing cloud infrastructure with Nix and Terranix.

---

## Available Guides

### [AWS Infrastructure](./aws-infrastructure.md)

Complete reference for the modular AWS infrastructure setup.

**Topics Covered**:
- Layered architecture (foundation, shared, services)
- VPC and networking configuration
- KMS keys for SOPS secrets
- S3 buckets and ECR repositories
- EC2 instance deployments
- Security groups and IAM roles
- Remote state management
- Cross-account access patterns

**When to Use**: Understanding the complete AWS infrastructure, deploying foundation and shared resources, or looking up configuration options.

---

### [Extending Infrastructure](./extending-infrastructure.md)

Practical guide to adding new services and customizing existing infrastructure.

**Topics Covered**:
- Adding new AWS services (complete web app example)
- Extending existing services
- VPN and monitoring stack examples
- Advanced Terraform patterns
- Testing infrastructure changes
- Best practices

**When to Use**: Adding a new service to AWS, customizing security groups or IAM policies, or implementing advanced patterns.

---

### [Next.js Deployment](./nextjs-deployment.md)

Complete guide to deploying Next.js applications on AWS using SST and OpenNext.

**Topics Covered**:
- SST + OpenNext architecture
- Development workflow with Nix
- CloudFront + Lambda configuration
- Environment variables and secrets
- Deployment stages and CI/CD
- Performance optimization
- Monitoring and troubleshooting

**When to Use**: Deploying Next.js apps to AWS, setting up a Vercel-like deployment system, or building serverless web applications.

---

## Quick Start

### 1. Understand the Architecture

Read [AWS Infrastructure](./aws-infrastructure.md#architecture) to understand the layered design:

```
Services (builder, matrix, webapp)
    ↓ References via remote state
Shared Resources (KMS, S3, ECR)
    ↓ References via remote state
Foundation (VPC, subnets, DNS)
```

### 2. Deploy Foundation

```bash
# Deploy networking
nix build .#tf-aws-foundation-network
cd result && terraform init && terraform apply

# Optional: Deploy DNS (if you have a domain)
nix build .#tf-aws-foundation-dns
cd result && terraform init && terraform apply
```

### 3. Deploy Shared Resources

```bash
# Deploy KMS
nix build .#tf-aws-shared-kms
cd result && terraform init && terraform apply

# Deploy S3
nix build .#tf-aws-shared-s3
cd result && terraform init && terraform apply
```

### 4. Deploy Services

```bash
# Deploy builder
nix build .#tf-aws-builder-stack
cd result && terraform init
echo 'builder_ami_id = "ami-xxxxx"' > terraform.tfvars
terraform apply

# Deploy Matrix
nix build .#tf-aws-matrix-stack
cd result && terraform init
cat > terraform.tfvars <<EOF
matrix_ami_id = "ami-xxxxx"
matrix_domain = "example.com"
matrix_zone_id = "Z1234..."
EOF
terraform apply
```

---

## Infrastructure Components

### Foundation Layer

**Modules**:
- `networking.nix` - VPC, subnets, internet gateway, routing
- `dns.nix` - Route 53 hosted zones (optional)

**State Files**:
- `foundation/network.tfstate`
- `foundation/dns.tfstate`

**Deploy First**: These resources are referenced by all other layers.

---

### Shared Layer

**Modules**:
- `kms.nix` - KMS keys for SOPS encryption
- `s3-artifacts.nix` - S3 buckets and ECR repositories

**State Files**:
- `shared/kms.tfstate`
- `shared/s3.tfstate`

**Deploy Second**: After foundation, before services.

---

### Service Layer

**Available Services**:

| Service | Description | State File |
|---------|-------------|------------|
| **builder** | NixOS remote builder | `services/builder/main.tfstate` |
| **matrix** | Matrix homeserver (Synapse) | `services/matrix/main.tfstate` |
| **partners** | Cross-account IAM roles | `services/partners/main.tfstate` |

**Each Service Includes**:
- IAM role and policies
- Security group rules
- EC2 compute resources
- Service-specific resources (DNS, databases, etc.)

---

## Common Tasks

### Add a New Port to Security Group

Edit the service's `security-group.nix`:

```nix
resource.aws_security_group_rule.custom_port = {
  type = "ingress";
  from_port = 8080;
  to_port = 8080;
  protocol = "tcp";
  cidr_blocks = ["0.0.0.0/0"];
  security_group_id = "\${aws_security_group.service.id}";
  description = "Custom application port";
};
```

Rebuild and apply:
```bash
nix build .#tf-aws-service-stack
cd result && terraform apply
```

---

### Add IAM Permissions

Edit the service's `iam.nix`:

```nix
resource.aws_iam_role_policy.custom_policy = {
  name = "service-custom-policy";
  role = "\${aws_iam_role.service.id}";

  policy = builtins.toJSON {
    Version = "2012-10-17";
    Statement = [{
      Effect = "Allow";
      Action = ["s3:GetObject"];
      Resource = "arn:aws:s3:::bucket-name/*";
    }];
  };
};
```

---

### Reference Remote State

```nix
let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [
    remoteState.useFoundationNetwork  # VPC, subnets
    remoteState.useSharedKMS          # KMS key
  ];

  # Reference outputs
  vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";
  kms_key_arn = "\${data.terraform_remote_state.kms.outputs.kms_key_arn}";
}
```

---

### Add a New Service

1. Create modules in `nix/infra/aws/services/SERVICENAME/`
   - `iam.nix` - IAM role and policies
   - `security-group.nix` - Security group rules
   - `compute.nix` - EC2 instances and resources

2. Create composition in `nix/infra/aws/compositions/SERVICENAME-stack.nix`
   - Import service modules
   - Define Terraform backend
   - Configure provider

3. Register in `flake.nix`
   ```nix
   packages.x86_64-linux.tf-aws-SERVICENAME-stack = terranix.lib.terranixConfiguration {
     system = "x86_64-linux";
     modules = [ ./nix/infra/aws/compositions/SERVICENAME-stack.nix ];
   };
   ```

4. Build and deploy
   ```bash
   nix build .#tf-aws-SERVICENAME-stack
   cd result && terraform init && terraform apply
   ```

See [Extending Infrastructure](./extending-infrastructure.md#adding-new-services) for a complete example.

---

## Remote State Reference

All infrastructure layers use Terraform remote state stored in the `wikigen-terraform-state` S3 bucket.

### Available Remote State References

```nix
remoteState.useFoundationNetwork  # VPC, subnets, routing
remoteState.useFoundationDNS      # Route 53 zones
remoteState.useSharedKMS          # KMS keys
remoteState.useSharedS3           # S3 buckets, ECR
```

### Foundation Network Outputs

```
vpc_id                  # VPC resource ID
vpc_cidr                # VPC CIDR block
public_subnet_ids       # List of public subnet IDs
private_subnet_ids      # List of private subnet IDs
internet_gateway_id     # Internet gateway ID
public_route_table_id   # Public route table ID
```

### Shared KMS Outputs

```
kms_key_id       # KMS key ID
kms_key_arn      # KMS key ARN (use in .sops.yaml)
kms_alias_arn    # KMS alias ARN
```

### Shared S3 Outputs

```
artifacts_bucket_name    # S3 bucket name
artifacts_bucket_arn     # S3 bucket ARN
ecr_repository_url       # ECR repository URL
ecr_repository_arn       # ECR repository ARN
```

---

## Helper Library

Location: `nix/infra/lib/`

### Remote State Helpers

```nix
# Create custom remote state reference
mkRemoteState = { name, key, bucket?, region? }: ...

# Pre-configured references
useFoundationNetwork
useFoundationDNS
useSharedKMS
useSharedS3
```

### Standard Tags

```nix
mkTags = { name, service?, environment?, ... }: {
  Name = name;
  Environment = environment;  # default: production
  ManagedBy = "terraform";
  Owner = "wikigen";
  Service = service;  # optional
};
```

### S3 Backend

```nix
mkS3Backend = { key, bucket?, region? }: {
  terraform.backend.s3 = {
    bucket = bucket;  # default: wikigen-terraform-state
    key = key;
    region = region;  # default: us-west-2
    encrypt = true;
    use_lockfile = true;
  };
};
```

---

## Terraform State Files

| Layer | State File | Contents |
|-------|-----------|----------|
| Foundation Network | `foundation/network.tfstate` | VPC, subnets, IGW, routing |
| Foundation DNS | `foundation/dns.tfstate` | Route 53 zones |
| Shared KMS | `shared/kms.tfstate` | KMS keys and aliases |
| Shared S3 | `shared/s3.tfstate` | S3 buckets, ECR repos |
| Builder | `services/builder/main.tfstate` | Builder EC2, IAM, SG |
| Matrix | `services/matrix/main.tfstate` | Matrix EC2, IAM, SG, DNS |
| Partners | `services/partners/main.tfstate` | Cross-account roles |

**Benefits of Separate State Files**:
- Reduced blast radius of changes
- Faster Terraform operations
- Independent deployment cycles
- Better team collaboration

---

## Building AMIs

Services expect pre-built AMIs. Build using nixos-generators:

```bash
# Build builder AMI
nix build .#ec2-builder-image

# Build Matrix AMI
nix build .#ec2-matrix-image

# Upload to S3
aws s3 cp result/nixos-*.vhd s3://wikigen-artifacts/amis/

# Import as AMI (see AWS Infrastructure guide for details)
aws ec2 import-snapshot ...
```

---

## Best Practices

### Security

- ✅ Restrict SSH access with `allowed_ssh_cidrs`
- ✅ Enable IMDSv2 on all EC2 instances
- ✅ Encrypt all EBS volumes and S3 buckets
- ✅ Use KMS key rotation
- ✅ Block public access on S3 buckets
- ✅ Use IAM instance profiles, not access keys

### Cost Optimization

- 💰 Right-size instances (start small, scale up)
- 💰 Set CloudWatch log retention periods
- 💰 Use ECR lifecycle policies
- 💰 Enable EBS volume deletion on termination
- 💰 Consider spot instances for non-critical workloads

### Reliability

- 🔒 Use Elastic IPs for static addresses
- 🔒 Separate state files for blast radius reduction
- 🔒 Lifecycle ignore on AMI to prevent recreation
- 🔒 Enable Terraform state locking
- 🔒 Health checks for all critical services

### Maintainability

- 📝 One concern per module file
- 📝 Consistent naming conventions
- 📝 Comprehensive outputs
- 📝 Default tags on all resources
- 📝 Document all variables

---

## Troubleshooting

### Remote State Not Found

**Issue**: `Error reading remote state`

**Solution**: Ensure foundation layer is deployed:
```bash
nix build .#tf-aws-foundation-network
cd result && terraform init && terraform apply
```

---

### KMS Decrypt Failures

**Issue**: Instance can't decrypt SOPS secrets

**Solution**: Verify IAM role has KMS permissions:
```bash
aws iam get-role-policy \
  --role-name SERVICE-role \
  --policy-name SERVICE-kms-decrypt
```

---

### AMI Not Found

**Issue**: `InvalidAMIID.NotFound`

**Solution**: Build and import AMI first, then update `terraform.tfvars`.

---

## Related Documentation

- **[Builder Deployment](../deployment/builder.md)** - Remote Nix builder setup
- **[Matrix Deployment](../deployment/terraform-matrix.md)** - Matrix homeserver
- **[SOPS Secrets](../secrets-management/sops.md)** - KMS-based secrets management
- **[Cloud Base Modules](../../architecture/structure.md#cloud-modules)** - EC2/GCE configs

---

## External References

- [Terranix Documentation](https://terranix.org/)
- [Terraform AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [AWS Well-Architected Framework](https://aws.amazon.com/architecture/well-architected/)
- [NixOS Generators](https://github.com/nix-community/nixos-generators)
