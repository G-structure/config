# AWS EC2 Builder Infrastructure with Terranix
# This deploys a dedicated x86_64 NixOS EC2 instance as a remote Nix builder
# with KMS-based SOPS secrets management.
{ lib, ... }:

{
  # Variables
  variable = {
    builder_instance_type = {
      type    = "string";
      default = "t3.large";
      description = "EC2 instance type for the builder (t3.large = 2 vCPU, 8GB RAM)";
    };

    builder_volume_size = {
      type    = "number";
      default = 100;
      description = "Root volume size in GB (needs space for /nix/store)";
    };

    builder_ami_id = {
      type        = "string";
      description = "AMI ID for the NixOS builder (build with nix build .#ec2-builder-image)";
    };

    builder_ssh_public_key = {
      type        = "string";
      description = "SSH public key for accessing the builder";
    };

    allowed_ssh_cidrs = {
      type    = "list(string)";
      default = ["0.0.0.0/0"];
      description = "CIDR blocks allowed to SSH to the builder";
    };
  };

  # Data sources
  data.aws_caller_identity.current = {};
  data.aws_region.current = {};

  # IAM Role for Builder Instance
  resource.aws_iam_role.builder = {
    name = "nixos-builder-role";
    description = "IAM role for NixOS builder EC2 instance";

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
      Name    = "nixos-builder-role";
      Service = "nix-builder";
    };
  };

  # IAM Policy for KMS Decrypt (for SOPS)
  resource.aws_iam_role_policy.builder_kms_decrypt = {
    name = "nixos-builder-kms-decrypt";
    role = "\${aws_iam_role.builder.id}";

    policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [{
        Effect = "Allow";
        Action = [
          "kms:Decrypt"
          "kms:DescribeKey"
        ];
        Resource = "\${aws_kms_key.sops_nix_builder.arn}";
      }];
    };
  };

  # IAM Policy for CloudWatch Logs
  resource.aws_iam_role_policy.builder_cloudwatch = {
    name = "nixos-builder-cloudwatch";
    role = "\${aws_iam_role.builder.id}";

    policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [{
        Effect = "Allow";
        Action = [
          "logs:CreateLogGroup"
          "logs:CreateLogStream"
          "logs:PutLogEvents"
          "logs:DescribeLogStreams"
        ];
        Resource = "arn:aws:logs:\${data.aws_region.current.name}:\${data.aws_caller_identity.current.account_id}:log-group:/aws/ec2/nixos-builder:*";
      }];
    };
  };

  # IAM Policy for SSM (Systems Manager) - Optional but useful for debugging
  resource.aws_iam_role_policy_attachment.builder_ssm = {
    role       = "\${aws_iam_role.builder.name}";
    policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore";
  };

  # IAM Instance Profile
  resource.aws_iam_instance_profile.builder = {
    name = "nixos-builder-profile";
    role = "\${aws_iam_role.builder.name}";

    tags = {
      Name    = "nixos-builder-profile";
      Service = "nix-builder";
    };
  };

  # Security Group for Builder
  resource.aws_security_group.builder = {
    name        = "nixos-builder-sg";
    description = "Security group for NixOS builder instance";
    vpc_id      = "\${aws_vpc.main.id}";

    tags = {
      Name    = "nixos-builder-sg";
      Service = "nix-builder";
    };
  };

  # SSH ingress rule
  resource.aws_security_group_rule.builder_ssh_ingress = {
    type              = "ingress";
    from_port         = 22;
    to_port           = 22;
    protocol          = "tcp";
    cidr_blocks       = "\${var.allowed_ssh_cidrs}";
    security_group_id = "\${aws_security_group.builder.id}";
    description       = "SSH access for builder management";
  };

  # Optional: Nix binary cache (nix-serve) ingress
  resource.aws_security_group_rule.builder_nix_serve_ingress = {
    type              = "ingress";
    from_port         = 5000;
    to_port           = 5000;
    protocol          = "tcp";
    cidr_blocks       = "\${var.allowed_ssh_cidrs}";
    security_group_id = "\${aws_security_group.builder.id}";
    description       = "Nix binary cache (nix-serve) access";
  };

  # Egress rule - allow all outbound
  resource.aws_security_group_rule.builder_egress = {
    type              = "egress";
    from_port         = 0;
    to_port           = 0;
    protocol          = "-1";
    cidr_blocks       = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.builder.id}";
    description       = "Allow all outbound traffic";
  };

  # SSH Key Pair for Builder
  resource.aws_key_pair.builder = {
    key_name   = "nixos-builder-key";
    public_key = "\${var.builder_ssh_public_key}";

    tags = {
      Name    = "nixos-builder-key";
      Service = "nix-builder";
    };
  };

  # Elastic IP for Builder (static IP for SSH config)
  resource.aws_eip.builder = {
    domain = "vpc";

    tags = {
      Name    = "nixos-builder-eip";
      Service = "nix-builder";
    };
  };

  # EC2 Instance for Builder
  resource.aws_instance.builder = {
    ami                    = "\${var.builder_ami_id}";
    instance_type          = "\${var.builder_instance_type}";
    key_name               = "\${aws_key_pair.builder.key_name}";
    iam_instance_profile   = "\${aws_iam_instance_profile.builder.name}";
    subnet_id              = "\${aws_subnet.public[0].id}";
    vpc_security_group_ids = ["\${aws_security_group.builder.id}"];

    # Root volume configuration
    root_block_device = {
      volume_type           = "gp3";
      volume_size           = "\${var.builder_volume_size}";
      delete_on_termination = true;
      encrypted             = true;

      tags = {
        Name = "nixos-builder-root";
      };
    };

    # User data for initial setup - adds SSH key for admin user
    user_data = ''
      #!/bin/bash
      # This script runs on first boot
      echo "NixOS Builder Instance Starting" | systemd-cat -t builder-init

      # Add SSH key to admin user (temporary until AMI is rebuilt)
      mkdir -p /home/admin/.ssh
      echo "''${var.builder_ssh_public_key}" >> /home/admin/.ssh/authorized_keys
      chown -R admin:users /home/admin/.ssh
      chmod 700 /home/admin/.ssh
      chmod 600 /home/admin/.ssh/authorized_keys
    '';

    # Enable detailed monitoring
    monitoring = true;

    # Metadata options (IMDSv2 required for better security)
    metadata_options = {
      http_endpoint               = "enabled";
      http_tokens                 = "required";  # Require IMDSv2
      http_put_response_hop_limit = 1;
      instance_metadata_tags      = "enabled";
    };

    tags = {
      Name        = "nixos-builder";
      Service     = "nix-builder";
      Environment = "production";
    };

    # Lifecycle rules
    lifecycle = {
      ignore_changes = ["ami"];  # Don't recreate on AMI updates unless explicitly desired
    };
  };

  # Associate Elastic IP with Builder Instance
  resource.aws_eip_association.builder = {
    instance_id   = "\${aws_instance.builder.id}";
    allocation_id = "\${aws_eip.builder.id}";
  };

  # CloudWatch Log Group for Builder
  resource.aws_cloudwatch_log_group.builder = {
    name              = "/aws/ec2/nixos-builder";
    retention_in_days = 14;
    kms_key_id        = "\${aws_kms_key.sops_nix_builder.arn}";

    tags = {
      Name    = "nixos-builder-logs";
      Service = "nix-builder";
    };
  };

  # Outputs
  output.builder_instance_id = {
    value       = "\${aws_instance.builder.id}";
    description = "EC2 instance ID of the builder";
  };

  output.builder_public_ip = {
    value       = "\${aws_eip.builder.public_ip}";
    description = "Public IP address of the builder (use this for SSH)";
  };

  output.builder_private_ip = {
    value       = "\${aws_instance.builder.private_ip}";
    description = "Private IP address of the builder";
  };

  output.builder_iam_role_arn = {
    value       = "\${aws_iam_role.builder.arn}";
    description = "IAM role ARN for the builder instance";
  };

  output.builder_security_group_id = {
    value       = "\${aws_security_group.builder.id}";
    description = "Security group ID for the builder";
  };
}
