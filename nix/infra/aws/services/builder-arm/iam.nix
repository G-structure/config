# Builder ARM Service: IAM Role and Policies
# IAM role for the ARM builder instance with KMS decrypt and CloudWatch permissions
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

  # IAM Role for ARM Builder Instance
  resource.aws_iam_role.builder_arm = {
    name = "nixos-builder-arm-role";
    description = "IAM role for NixOS ARM builder EC2 instance";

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
      Name = "nixos-builder-arm-role";
      Service = "nix-builder-arm";
    };
  };

  # IAM Policy for KMS Decrypt (for SOPS)
  resource.aws_iam_role_policy.builder_arm_kms_decrypt = {
    name = "nixos-builder-arm-kms-decrypt";
    role = "\${aws_iam_role.builder_arm.id}";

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
  resource.aws_iam_role_policy.builder_arm_cloudwatch = {
    name = "nixos-builder-arm-cloudwatch";
    role = "\${aws_iam_role.builder_arm.id}";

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
        Resource = "arn:aws:logs:\${data.aws_region.current.name}:\${data.aws_caller_identity.current.account_id}:log-group:/aws/ec2/nixos-builder-arm:*";
      }];
    };
  };

  # IAM Policy for SSM (Systems Manager) - Optional but useful for debugging
  resource.aws_iam_role_policy_attachment.builder_arm_ssm = {
    role = "\${aws_iam_role.builder_arm.name}";
    policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore";
  };

  # IAM Instance Profile
  resource.aws_iam_instance_profile.builder_arm = {
    name = "nixos-builder-arm-profile";
    role = "\${aws_iam_role.builder_arm.name}";

    tags = {
      Name = "nixos-builder-arm-profile";
      Service = "nix-builder-arm";
    };
  };

  # Outputs
  output.builder_arm_iam_role_arn = {
    value = "\${aws_iam_role.builder_arm.arn}";
    description = "IAM role ARN for the ARM builder instance";
  };

  output.builder_arm_instance_profile_name = {
    value = "\${aws_iam_instance_profile.builder_arm.name}";
    description = "Instance profile name for the ARM builder";
  };
}
