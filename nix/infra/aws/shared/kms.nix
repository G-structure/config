# AWS Shared: KMS Keys for SOPS Secrets Management
# This KMS key is used to encrypt/decrypt SOPS secrets on EC2 instances
# using IAM role-based authentication instead of age/PGP keys.
# Individual services grant themselves decrypt access via their IAM policies.
{ lib, ... }:

{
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
      key = "shared/kms.tfstate";
      region = "us-west-2";
      encrypt = true;
      use_lockfile = true;
    };
  };

  provider.aws = {
    region = "us-west-2";
    default_tags = {
      tags = {
        Environment = "production";
        ManagedBy = "terraform";
        Owner = "wikigen";
        Layer = "shared";
      };
    };
  };

  # Data source to get current AWS account ID
  data.aws_caller_identity.current = {};

  # KMS key for SOPS encryption/decryption
  resource.aws_kms_key.sops_nix_builder = {
    description               = "KMS key for NixOS builder SOPS secrets";
    key_usage                 = "ENCRYPT_DECRYPT";
    customer_master_key_spec  = "SYMMETRIC_DEFAULT";
    enable_key_rotation       = true;
    deletion_window_in_days   = 10;

    # Key policy - controls who can use the key
    policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [
        # Root account full access (required for key management)
        {
          Sid       = "Enable IAM Root Permissions";
          Effect    = "Allow";
          Principal = {
            AWS = "arn:aws:iam::\${data.aws_caller_identity.current.account_id}:root";
          };
          Action    = "kms:*";
          Resource  = "*";
        }
        # Note: Individual services (builder, matrix, etc.) should grant themselves
        # KMS decrypt access via their own IAM role policies, referencing this key ARN
        # via remote state outputs
        # Allow CloudWatch Logs to use the key (for encryption at rest)
        {
          Sid       = "Allow CloudWatch Logs";
          Effect    = "Allow";
          Principal = {
            Service = "logs.\${data.aws_region.current.name}.amazonaws.com";
          };
          Action    = [
            "kms:Encrypt"
            "kms:Decrypt"
            "kms:ReEncrypt*"
            "kms:GenerateDataKey*"
            "kms:CreateGrant"
            "kms:DescribeKey"
          ];
          Resource  = "*";
          Condition = {
            ArnLike = {
              "kms:EncryptionContext:aws:logs:arn" = "arn:aws:logs:\${data.aws_region.current.name}:\${data.aws_caller_identity.current.account_id}:*";
            };
          };
        }
      ];
    };

    tags = {
      Name    = "sops-nix-builder";
      Purpose = "SOPS secrets encryption for NixOS builder";
      Service = "nix-builder";
    };
  };

  # KMS key alias for easier reference
  resource.aws_kms_alias.sops_nix_builder = {
    name          = "alias/sops-nix-builder";
    target_key_id = "\${aws_kms_key.sops_nix_builder.key_id}";
  };

  # Data source for current region
  data.aws_region.current = {};

  # Outputs
  output.kms_key_id = {
    value       = "\${aws_kms_key.sops_nix_builder.key_id}";
    description = "KMS key ID for SOPS encryption";
  };

  output.kms_key_arn = {
    value       = "\${aws_kms_key.sops_nix_builder.arn}";
    description = "KMS key ARN for SOPS encryption (use this in .sops.yaml)";
  };

  output.kms_alias_arn = {
    value       = "\${aws_kms_alias.sops_nix_builder.arn}";
    description = "KMS key alias ARN";
  };
}
