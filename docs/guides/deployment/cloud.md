---
title: Cloud Deployment
---


Guide to deploying this configuration on AWS EC2 and GCP GCE.

---

## Status

**✅ Current** - AWS infrastructure is implemented using Terranix. EC2 images and deployment workflows are functional.

This document describes the cloud deployment capabilities. For detailed AWS infrastructure documentation, see [AWS Infrastructure Guide](../infrastructure/aws-infrastructure.md).

---

## Overview

This configuration will support cloud deployment with:
- AWS EC2 instances
- GCP GCE instances
- Cloud-init integration
- Automated provisioning
- Remote management

---

## Architecture

### Cloud Base Modules

**AWS EC2** (`nix/modules/cloud/ec2-base.nix` - placeholder):

```nix
{ config, pkgs, lib, ... }:
{
  # EC2-specific configuration
  boot.loader.grub.device = "/dev/xvda";

  services.cloud-init.enable = true;

  networking.firewall.allowedTCPPorts = [ 22 ];

  # EC2 metadata service
  services.amazon-ssm-agent.enable = true;
}
```

**GCP GCE** (`nix/modules/cloud/gce-base.nix` - placeholder):

```nix
{ config, pkgs, lib, ... }:
{
  # GCE-specific configuration
  boot.loader.grub.device = "/dev/sda";

  services.cloud-init.enable = true;

  # GCP guest agent
  services.google-guest-agent.enable = true;
}
```

---

## AWS EC2 Deployment (Planned)

### Build AMI

```bash
# Build custom AMI with nixos-generators
nix build .#nixosConfigurations.ec2-instance.config.system.build.amazonImage

# Upload to AWS
aws ec2 import-image --disk-containers file://image.json
```

### Launch Instance

```bash
# Create instance with Terraform
terraform init
terraform apply

# Or with AWS CLI
aws ec2 run-instances \
  --image-id ami-xxxxx \
  --instance-type t3.medium \
  --key-name your-key \
  --user-data file://cloud-init.yaml
```

### Remote Deployment

```bash
# Deploy configuration to EC2
nixos-rebuild switch --flake .#ec2-instance \
  --target-host ec2-user@instance-ip \
  --build-host localhost
```

---

## GCP GCE Deployment (Planned)

### Build GCE Image

```bash
# Build GCE image
nix build .#nixosConfigurations.gce-instance.config.system.build.googleComputeImage

# Upload to GCP
gcloud compute images create nixos-image \
  --source-uri gs://bucket/image.tar.gz
```

### Launch Instance

```bash
# Create instance
gcloud compute instances create nixos-vm \
  --image nixos-image \
  --machine-type n1-standard-2 \
  --zone us-central1-a
```

### Remote Deployment

```bash
# Deploy to GCE
nixos-rebuild switch --flake .#gce-instance \
  --target-host user@instance-ip \
  --build-host localhost
```

---

## Cloud Configuration

### Example EC2 Config

```nix
# hosts/ec2-web.nix
{ config, pkgs, ... }:
{
  imports = [
    ../nix/modules/common.nix
    ../nix/modules/linux-base.nix
    ../nix/modules/cloud/ec2-base.nix
  ];

  # Web server
  services.nginx.enable = true;

  # Auto-updates
  system.autoUpgrade.enable = true;

  # Monitoring
  services.prometheus.exporters.node.enable = true;
}
```

### Cloud-Init Integration

```yaml
# cloud-init.yaml
#cloud-config
users:
  - name: admin
    groups: wheel
    sudo: ALL=(ALL) NOPASSWD:ALL
    ssh_authorized_keys:
      - ssh-ed25519 AAAA...

write_files:
  - path: /etc/nixos/flake.nix
    content: |
      # Nix configuration

runcmd:
  - git clone https://github.com/user/Config.git /etc/nixos
  - nixos-rebuild switch --flake /etc/nixos#cloud-instance
```

---

## Terraform Integration

### Using Terranix (Implemented)

This configuration includes a complete modular AWS infrastructure using Terranix. See the [AWS Infrastructure Guide](../infrastructure/aws-infrastructure.md) for full details.

**Quick example - Deploy a NixOS builder**:

```bash
# Build the infrastructure configuration
nix build .#tf-aws-builder-stack

# Navigate to generated terraform
cd result

# Initialize Terraform
terraform init

# Create terraform.tfvars with your settings
cat > terraform.tfvars <<EOF
builder_ami_id = "ami-xxxxx"
builder_ssh_public_key = "ssh-ed25519 AAAA..."
EOF

# Deploy
terraform plan
terraform apply
```

**Available infrastructure stacks**:
- `tf-aws-foundation-network` - VPC and networking
- `tf-aws-shared-kms` - KMS keys for SOPS
- `tf-aws-builder-stack` - Remote NixOS builder
- `tf-aws-matrix-stack` - Matrix homeserver

See [AWS Infrastructure Guide](../infrastructure/aws-infrastructure.md) for complete documentation.

---

## Image Building (Implemented)

### Available Cloud Images

This configuration includes pre-configured cloud images using nixos-generators:

**AWS EC2 Images**:
```bash
# Build generic EC2 AMI (x86_64)
nix build .#ec2-image

# Build EC2 Builder AMI (dedicated remote builder, 100GB)
nix build .#ec2-builder-image

# Build EC2 Matrix AMI (Matrix homeserver with Synapse, 50GB)
nix build .#ec2-matrix-image

# Build ARM64 EC2 AMI (Graviton)
nix build .#ec2-image-arm
```

**GCP GCE Image**:
```bash
# Build GCE image
nix build .#gce-image
```

### Image Configuration

Images are configured in `flake.nix` using nixos-generators:

```nix
# Example: EC2 Builder AMI
ec2-builder-image = inputs.nixos-generators.nixosGenerate {
  system = "x86_64-linux";
  format = "amazon";
  modules = [
    inputs.sops-nix.nixosModules.sops
    ./nix/modules/cloud/ec2-base.nix
    ./hosts/ec2-builder.nix
    { virtualisation.diskSize = 102400; }  # 100GB for /nix/store
  ];
};
```

Each image includes:
- EC2-optimized kernel and boot configuration
- Cloud-init for initial setup
- SOPS support for secrets management
- Appropriate disk sizes for the use case

### Uploading to AWS

After building, upload the AMI to AWS:

```bash
# Build the image
nix build .#ec2-builder-image

# Find the VHD file
ls -lh result/

# Upload to S3
aws s3 cp result/nixos-*.vhd s3://your-bucket/amis/

# Import as snapshot
aws ec2 import-snapshot \
  --description "NixOS Builder $(date +%Y%m%d)" \
  --disk-container "Format=VHD,UserBucket={S3Bucket=your-bucket,S3Key=amis/nixos-*.vhd}"

# Wait for import to complete, then register as AMI
aws ec2 register-image \
  --name "nixos-builder-$(date +%Y%m%d)" \
  --architecture x86_64 \
  --root-device-name /dev/xvda \
  --block-device-mappings "DeviceName=/dev/xvda,Ebs={SnapshotId=snap-xxxxx}"
```

---

## Auto-Scaling (Planned)

### AWS Auto Scaling Group

```nix
# terranix/asg.nix
resource.aws_launch_template.nixos = {
  image_id = "ami-xxxxx";
  instance_type = "t3.medium";

  user_data = base64encode(''
    #!/bin/bash
    nixos-rebuild switch --flake github:user/Config#ec2-web
  '');
};

resource.aws_autoscaling_group.nixos = {
  launch_template = {
    id = "\${aws_launch_template.nixos.id}";
  };
  min_size = 2;
  max_size = 10;
};
```

---

## Monitoring & Logging (Planned)

### CloudWatch Integration

```nix
# EC2 with CloudWatch
services.amazon-cloudwatch-agent = {
  enable = true;
  config = {
    logs = {
      logs_collected = {
        files = {
          collect_list = [
            {
              file_path = "/var/log/syslog";
              log_group_name = "/aws/ec2/nixos";
            }
          ];
        };
      };
    };
  };
};
```

### Prometheus Monitoring

```nix
# Prometheus exporters
services.prometheus.exporters = {
  node.enable = true;
  systemd.enable = true;
};

# Open firewall for Prometheus
networking.firewall.allowedTCPPorts = [ 9100 9558 ];
```

---

## Roadmap

### Phase 1: Image Building
- [ ] nixos-generators integration
- [ ] AWS AMI builds
- [ ] GCP image builds
- [ ] Automated image uploads

### Phase 2: Basic Deployment
- [ ] EC2 deployment tested
- [ ] GCE deployment tested
- [ ] Cloud-init integration
- [ ] Remote rebuild

### Phase 3: Advanced Features
- [ ] Terranix integration
- [ ] Auto-scaling groups
- [ ] Load balancer support
- [ ] Monitoring/logging

### Phase 4: Production Ready
- [ ] High availability
- [ ] Disaster recovery
- [ ] Cost optimization
- [ ] Security hardening

---

## Best Practices (When Implemented)

### Security

```nix
# Hardened configuration
security.sudo.wheelNeedsPassword = true;
services.openssh.settings.PasswordAuthentication = false;
services.openssh.settings.PermitRootLogin = "no";

# Automatic updates
system.autoUpgrade = {
  enable = true;
  allowReboot = true;
  dates = "04:00";
};
```

### Cost Optimization

```nix
# Use spot instances where appropriate
# Implement auto-scaling based on metrics
# Schedule non-prod instances
```

---

## Next Steps

- **[Darwin Deployment](./darwin.md)** - macOS deployment (current)
- **[NixOS Deployment](./nixos.md)** - Linux deployment (planned)
- **[Design Doc](../../architecture/design.md)** - Architecture details

---

## Related Documentation

- [Structure Guide](../../architecture/structure.md) - Module system
- [Design Philosophy](../../architecture/design.md) - Cloud strategy

---

## External References

- [nixos-generators](https://github.com/nix-community/nixos-generators) - Image builder
- [Terranix](https://terranix.org/) - Terraform in Nix
- [NixOS on AWS](https://nixos.wiki/wiki/NixOS_on_AWS) - Wiki guide
- [NixOS on GCP](https://nixos.wiki/wiki/Google_Cloud_Platform) - Wiki guide

---

**Status:** 📋 Planned - [Contribute on GitHub](#)
