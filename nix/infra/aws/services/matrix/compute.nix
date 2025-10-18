# Matrix Service: Compute Resources
# EC2 instance, Elastic IP, and CloudWatch logs for Matrix homeserver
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
    matrix_instance_type = {
      type = "string";
      default = "t3.medium";
      description = "EC2 instance type for Matrix (t3.medium = 2 vCPU, 4GB RAM)";
    };

    matrix_volume_size = {
      type = "number";
      default = 50;
      description = "Root volume size in GB (Matrix, PostgreSQL, media storage)";
    };

    matrix_ami_id = {
      type = "string";
      description = "AMI ID for Matrix server (build with nix build .#ec2-matrix-image)";
    };

    matrix_ssh_public_key = {
      type = "string";
      description = "SSH public key for accessing the Matrix server";
      default = "";
    };
  };

  # Data sources
  data.aws_caller_identity.current = {};
  data.aws_region.current = {};

  # SSH Key Pair for Matrix (optional - can bake into AMI)
  resource.aws_key_pair.matrix = {
    count = "\${var.matrix_ssh_public_key != \"\" ? 1 : 0}";
    key_name = "matrix-server-key";
    public_key = "\${var.matrix_ssh_public_key}";

    tags = {
      Name = "matrix-server-key";
      Service = "matrix";
    };
  };

  # Elastic IP for Matrix Server
  resource.aws_eip.matrix = {
    domain = "vpc";

    tags = {
      Name = "matrix-server-eip";
      Service = "matrix";
    };
  };

  # EC2 Instance for Matrix
  resource.aws_instance.matrix = {
    ami = "\${var.matrix_ami_id}";
    instance_type = "\${var.matrix_instance_type}";
    key_name = "\${var.matrix_ssh_public_key != \"\" ? aws_key_pair.matrix[0].key_name : null}";
    # References from other matrix modules (same composition)
    iam_instance_profile = "\${aws_iam_instance_profile.matrix.name}";
    vpc_security_group_ids = ["\${aws_security_group.matrix.id}"];
    # Reference subnet from foundation layer
    subnet_id = "\${data.terraform_remote_state.network.outputs.public_subnet_ids[0]}";

    # Root volume configuration
    root_block_device = {
      volume_type = "gp3";
      volume_size = "\${var.matrix_volume_size}";
      delete_on_termination = true;
      encrypted = true;

      tags = {
        Name = "matrix-server-root";
      };
    };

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
      Name = "matrix-homeserver";
      Service = "matrix";
      Environment = "production";
    };

    # Lifecycle rules
    lifecycle = {
      ignore_changes = ["ami"]; # Don't recreate on AMI updates unless explicitly desired
    };
  };

  # Associate Elastic IP with Matrix Instance
  resource.aws_eip_association.matrix = {
    instance_id = "\${aws_instance.matrix.id}";
    allocation_id = "\${aws_eip.matrix.id}";
  };

  # CloudWatch Log Group for Matrix
  resource.aws_cloudwatch_log_group.matrix = {
    name = "/aws/ec2/matrix-server";
    retention_in_days = 30;
    # Reference KMS key from shared module via remote state
    kms_key_id = "\${data.terraform_remote_state.kms.outputs.kms_key_arn}";

    tags = {
      Name = "matrix-server-logs";
      Service = "matrix";
    };
  };

  # Outputs
  output.matrix_instance_id = {
    value = "\${aws_instance.matrix.id}";
    description = "EC2 instance ID of the Matrix server";
  };

  output.matrix_public_ip = {
    value = "\${aws_eip.matrix.public_ip}";
    description = "Public IP address of the Matrix server";
  };

  output.matrix_private_ip = {
    value = "\${aws_instance.matrix.private_ip}";
    description = "Private IP address of the Matrix server";
  };
}
