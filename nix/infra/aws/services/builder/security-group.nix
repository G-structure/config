# Builder Service: Security Group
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
    allowed_ssh_cidrs = {
      type = "list(string)";
      default = ["0.0.0.0/0"];
      description = "CIDR blocks allowed to SSH to the builder";
    };
  };

  # Security Group for Builder
  resource.aws_security_group.builder = {
    name = "nixos-builder-sg";
    description = "Security group for NixOS builder instance";
    # Reference VPC from foundation layer
    vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";

    tags = {
      Name = "nixos-builder-sg";
      Service = "nix-builder";
    };
  };

  # SSH ingress rule
  resource.aws_security_group_rule.builder_ssh_ingress = {
    type = "ingress";
    from_port = 22;
    to_port = 22;
    protocol = "tcp";
    cidr_blocks = "\${var.allowed_ssh_cidrs}";
    security_group_id = "\${aws_security_group.builder.id}";
    description = "SSH access for builder management";
  };

  # Optional: Nix binary cache (nix-serve) ingress
  resource.aws_security_group_rule.builder_nix_serve_ingress = {
    type = "ingress";
    from_port = 5000;
    to_port = 5000;
    protocol = "tcp";
    cidr_blocks = "\${var.allowed_ssh_cidrs}";
    security_group_id = "\${aws_security_group.builder.id}";
    description = "Nix binary cache (nix-serve) access";
  };

  # Egress rule - allow all outbound
  resource.aws_security_group_rule.builder_egress = {
    type = "egress";
    from_port = 0;
    to_port = 0;
    protocol = "-1";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.builder.id}";
    description = "Allow all outbound traffic";
  };

  # Outputs
  output.builder_security_group_id = {
    value = "\${aws_security_group.builder.id}";
    description = "Security group ID for the builder";
  };
}
