# Builder Service: IAM Role and Policies
# IAM role for the builder instance with KMS decrypt and CloudWatch permissions
{ lib, ... }:

let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [
    remoteState.useSharedKMS
  ];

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
      Name = "nixos-builder-role";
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
        # Reference KMS key from shared module via remote state
        Resource = "\${data.terraform_remote_state.kms.outputs.kms_key_arn}";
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
    role = "\${aws_iam_role.builder.name}";
    policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore";
  };

  # IAM Instance Profile
  resource.aws_iam_instance_profile.builder = {
    name = "nixos-builder-profile";
    role = "\${aws_iam_role.builder.name}";

    tags = {
      Name = "nixos-builder-profile";
      Service = "nix-builder";
    };
  };

  # Outputs
  output.builder_iam_role_arn = {
    value = "\${aws_iam_role.builder.arn}";
    description = "IAM role ARN for the builder instance";
  };

  output.builder_instance_profile_name = {
    value = "\${aws_iam_instance_profile.builder.name}";
    description = "Instance profile name for the builder";
  };
}
