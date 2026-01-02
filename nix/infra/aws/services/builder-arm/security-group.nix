# Builder ARM Service: Security Group
# Security group rules for SSH and Nix binary cache access
{ lib, ... }:

let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [
    remoteState.useFoundationNetwork
  ];

  # Variables
  variable = {
    allowed_ssh_cidrs_arm = {
      type = "list(string)";
      default = ["0.0.0.0/0"];
      description = "CIDR blocks allowed to SSH to the ARM builder";
    };
  };

  # Security Group for ARM Builder
  resource.aws_security_group.builder_arm = {
    name = "nixos-builder-arm-sg";
    description = "Security group for NixOS ARM builder instance";
    # Reference VPC from foundation layer
    vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";

    tags = {
      Name = "nixos-builder-arm-sg";
      Service = "nix-builder-arm";
    };
  };

  # SSH ingress rule
  resource.aws_security_group_rule.builder_arm_ssh_ingress = {
    type = "ingress";
    from_port = 22;
    to_port = 22;
    protocol = "tcp";
    cidr_blocks = "\${var.allowed_ssh_cidrs_arm}";
    security_group_id = "\${aws_security_group.builder_arm.id}";
    description = "SSH access for ARM builder management";
  };

  # Optional: Nix binary cache (nix-serve) ingress
  resource.aws_security_group_rule.builder_arm_nix_serve_ingress = {
    type = "ingress";
    from_port = 5000;
    to_port = 5000;
    protocol = "tcp";
    cidr_blocks = "\${var.allowed_ssh_cidrs_arm}";
    security_group_id = "\${aws_security_group.builder_arm.id}";
    description = "Nix binary cache (nix-serve) access";
  };

  # Egress rule - allow all outbound
  resource.aws_security_group_rule.builder_arm_egress = {
    type = "egress";
    from_port = 0;
    to_port = 0;
    protocol = "-1";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.builder_arm.id}";
    description = "Allow all outbound traffic";
  };

  # Outputs
  output.builder_arm_security_group_id = {
    value = "\${aws_security_group.builder_arm.id}";
    description = "Security group ID for the ARM builder";
  };
}
