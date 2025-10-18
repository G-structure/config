# Matrix Service: IAM Role and Policies
# IAM role for Matrix homeserver instance with KMS decrypt and CloudWatch permissions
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

  # IAM Role for Matrix Instance
  resource.aws_iam_role.matrix = {
    name = "matrix-server-role";
    description = "IAM role for Matrix homeserver EC2 instance";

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
      Name = "matrix-server-role";
      Service = "matrix";
    };
  };

  # IAM Policy for KMS Decrypt (for SOPS secrets)
  resource.aws_iam_role_policy.matrix_kms_decrypt = {
    name = "matrix-server-kms-decrypt";
    role = "\${aws_iam_role.matrix.id}";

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
  resource.aws_iam_role_policy.matrix_cloudwatch = {
    name = "matrix-server-cloudwatch";
    role = "\${aws_iam_role.matrix.id}";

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
        Resource = "arn:aws:logs:\${data.aws_region.current.name}:\${data.aws_caller_identity.current.account_id}:log-group:/aws/ec2/matrix-server:*";
      }];
    };
  };

  # IAM Policy for SSM (Systems Manager) - Optional but useful for debugging
  resource.aws_iam_role_policy_attachment.matrix_ssm = {
    role = "\${aws_iam_role.matrix.name}";
    policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore";
  };

  # IAM Instance Profile
  resource.aws_iam_instance_profile.matrix = {
    name = "matrix-server-profile";
    role = "\${aws_iam_role.matrix.name}";

    tags = {
      Name = "matrix-server-profile";
      Service = "matrix";
    };
  };

  # Outputs
  output.matrix_iam_role_arn = {
    value = "\${aws_iam_role.matrix.arn}";
    description = "IAM role ARN for the Matrix instance";
  };

  output.matrix_instance_profile_name = {
    value = "\${aws_iam_instance_profile.matrix.name}";
    description = "Instance profile name for Matrix";
  };
}
