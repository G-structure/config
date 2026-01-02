# Builder ARM Service: Compute Resources
# EC2 instance (Graviton/ARM), Elastic IP, CloudWatch logs, and SSH key pair
{ lib, ... }:

let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [
    remoteState.useFoundationNetwork
    remoteState.useSharedKMS
  ];

  # Variables
  variable = {
    builder_arm_instance_type = {
      type = "string";
      default = "t4g.large";
      description = "EC2 instance type for the ARM builder (t4g.large = 2 vCPU, 8GB RAM, Graviton2)";
    };

    builder_arm_volume_size = {
      type = "number";
      default = 100;
      description = "Root volume size in GB (needs space for /nix/store)";
    };

    builder_arm_ami_id = {
      type = "string";
      description = "AMI ID for the NixOS ARM builder (build with nix build .#ec2-builder-arm-image)";
    };

    builder_arm_ssh_public_key = {
      type = "string";
      description = "SSH public key for accessing the ARM builder";
    };
  };

  # Data sources
  data.aws_caller_identity.current = {};
  data.aws_region.current = {};

  # SSH Key Pair for ARM Builder
  resource.aws_key_pair.builder_arm = {
    key_name = "nixos-builder-arm-key";
    public_key = "\${var.builder_arm_ssh_public_key}";

    tags = {
      Name = "nixos-builder-arm-key";
      Service = "nix-builder-arm";
    };
  };

  # Elastic IP for ARM Builder (static IP for SSH config)
  resource.aws_eip.builder_arm = {
    domain = "vpc";

    tags = {
      Name = "nixos-builder-arm-eip";
      Service = "nix-builder-arm";
    };
  };

  # EC2 Instance for ARM Builder (Graviton)
  resource.aws_instance.builder_arm = {
    ami = "\${var.builder_arm_ami_id}";
    instance_type = "\${var.builder_arm_instance_type}";
    key_name = "\${aws_key_pair.builder_arm.key_name}";
    # References from other builder modules (same composition)
    iam_instance_profile = "\${aws_iam_instance_profile.builder_arm.name}";
    vpc_security_group_ids = ["\${aws_security_group.builder_arm.id}"];
    # Reference subnet from foundation layer
    subnet_id = "\${data.terraform_remote_state.network.outputs.public_subnet_ids[0]}";

    # Root volume configuration
    root_block_device = {
      volume_type = "gp3";
      volume_size = "\${var.builder_arm_volume_size}";
      delete_on_termination = true;
      encrypted = true;

      tags = {
        Name = "nixos-builder-arm-root";
      };
    };

    # User data for initial setup - adds SSH key for admin user
    user_data = ''
      #!/bin/bash
      # This script runs on first boot
      echo "NixOS ARM Builder Instance Starting" | systemd-cat -t builder-arm-init

      # Add SSH key to admin user (temporary until AMI is rebuilt)
      mkdir -p /home/admin/.ssh
      echo "''${var.builder_arm_ssh_public_key}" >> /home/admin/.ssh/authorized_keys
      chown -R admin:users /home/admin/.ssh
      chmod 700 /home/admin/.ssh
      chmod 600 /home/admin/.ssh/authorized_keys
    '';

    # Enable detailed monitoring
    monitoring = true;

    # Metadata options (IMDSv2 required for better security)
    metadata_options = {
      http_endpoint = "enabled";
      http_tokens = "required"; # Require IMDSv2
      http_put_response_hop_limit = 1;
      instance_metadata_tags = "enabled";
    };

    tags = {
      Name = "nixos-builder-arm";
      Service = "nix-builder-arm";
      Environment = "production";
      Architecture = "aarch64";
    };

    # Lifecycle rules
    lifecycle = {
      ignore_changes = ["ami"]; # Don't recreate on AMI updates unless explicitly desired
    };
  };

  # Associate Elastic IP with ARM Builder Instance
  resource.aws_eip_association.builder_arm = {
    instance_id = "\${aws_instance.builder_arm.id}";
    allocation_id = "\${aws_eip.builder_arm.id}";
  };

  # CloudWatch Log Group for ARM Builder
  resource.aws_cloudwatch_log_group.builder_arm = {
    name = "/aws/ec2/nixos-builder-arm";
    retention_in_days = 14;
    # Reference KMS key from shared module via remote state
    kms_key_id = "\${data.terraform_remote_state.kms.outputs.kms_key_arn}";

    tags = {
      Name = "nixos-builder-arm-logs";
      Service = "nix-builder-arm";
    };
  };

  # Outputs
  output.builder_arm_instance_id = {
    value = "\${aws_instance.builder_arm.id}";
    description = "EC2 instance ID of the ARM builder";
  };

  output.builder_arm_public_ip = {
    value = "\${aws_eip.builder_arm.public_ip}";
    description = "Public IP address of the ARM builder (use this for SSH)";
  };

  output.builder_arm_private_ip = {
    value = "\${aws_instance.builder_arm.private_ip}";
    description = "Private IP address of the ARM builder";
  };
}
