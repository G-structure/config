# Matrix Service: Security Group
# Security group rules for HTTP/HTTPS, TURN/STUN, and WebRTC relay ports
{ lib, ... }:

let
  remoteState = import ../../../lib/remote-state.nix { inherit lib; };
in
{
  imports = [
    remoteState.useFoundationNetwork
  ];

  # Security Group for Matrix
  resource.aws_security_group.matrix = {
    name = "matrix-server-sg";
    description = "Security group for Matrix homeserver";
    # Reference VPC from foundation layer
    vpc_id = "\${data.terraform_remote_state.network.outputs.vpc_id}";

    tags = {
      Name = "matrix-server-sg";
      Service = "matrix";
    };
  };

  # SSH (for administrative access)
  resource.aws_security_group_rule.matrix_ssh = {
    type = "ingress";
    from_port = 22;
    to_port = 22;
    protocol = "tcp";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.matrix.id}";
    description = "SSH for server administration";
  };

  # HTTP (for ACME challenge)
  resource.aws_security_group_rule.matrix_http = {
    type = "ingress";
    from_port = 80;
    to_port = 80;
    protocol = "tcp";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.matrix.id}";
    description = "HTTP for ACME and nginx";
  };

  # HTTPS (for Matrix APIs and federation)
  resource.aws_security_group_rule.matrix_https = {
    type = "ingress";
    from_port = 443;
    to_port = 443;
    protocol = "tcp";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.matrix.id}";
    description = "HTTPS for Matrix and federation";
  };

  # TURN UDP (standard TURN port)
  resource.aws_security_group_rule.matrix_turn_udp = {
    type = "ingress";
    from_port = 3478;
    to_port = 3478;
    protocol = "udp";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.matrix.id}";
    description = "TURN UDP for voice/video";
  };

  # TURNS TCP (TLS-encrypted TURN)
  resource.aws_security_group_rule.matrix_turns_tcp = {
    type = "ingress";
    from_port = 5349;
    to_port = 5349;
    protocol = "tcp";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.matrix.id}";
    description = "TURNS TCP for voice/video";
  };

  # TURNS UDP (TLS-encrypted TURN)
  resource.aws_security_group_rule.matrix_turns_udp = {
    type = "ingress";
    from_port = 5349;
    to_port = 5349;
    protocol = "udp";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.matrix.id}";
    description = "TURNS UDP for voice/video";
  };

  # TURN relay ports (UDP ephemeral range for WebRTC media)
  resource.aws_security_group_rule.matrix_turn_relay = {
    type = "ingress";
    from_port = 49152;
    to_port = 65535;
    protocol = "udp";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.matrix.id}";
    description = "TURN relay ports for WebRTC media";
  };

  # Egress - allow all outbound
  resource.aws_security_group_rule.matrix_egress = {
    type = "egress";
    from_port = 0;
    to_port = 0;
    protocol = "-1";
    cidr_blocks = ["0.0.0.0/0"];
    security_group_id = "\${aws_security_group.matrix.id}";
    description = "Allow all outbound traffic";
  };

  # Outputs
  output.matrix_security_group_id = {
    value = "\${aws_security_group.matrix.id}";
    description = "Security group ID for Matrix server";
  };
}
