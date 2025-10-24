# Matrix Service: DNS Records
# Route 53 records for matrix subdomain and TURN server
{ lib, ... }:

{
  # Variables
  variable = {
    matrix_domain = {
      type = "string";
      description = "Primary domain for Matrix (e.g., example.com)";
    };

    matrix_zone_id = {
      type = "string";
      description = "Route 53 hosted zone ID for the domain (leave empty to skip DNS)";
      default = "";
    };
  };

  # A record for matrix.${domain}
  resource.aws_route53_record.matrix = {
    count = "\${var.matrix_zone_id != \"\" ? 1 : 0}";
    zone_id = "\${var.matrix_zone_id}";
    name = "matrix.\${var.matrix_domain}";
    type = "A";
    ttl = 300;
    records = ["\${aws_eip.matrix.public_ip}"];
  };

  # A record for turn.${domain}
  resource.aws_route53_record.turn = {
    count = "\${var.matrix_zone_id != \"\" ? 1 : 0}";
    zone_id = "\${var.matrix_zone_id}";
    name = "turn.\${var.matrix_domain}";
    type = "A";
    ttl = 300;
    records = ["\${aws_eip.matrix.public_ip}"];
  };

  # Optional: Apex domain A record (if serving .well-known from same server)
  # Uncomment if you want ${domain} to point to Matrix server
  # resource.aws_route53_record.apex = {
  #   zone_id = "\${var.matrix_zone_id}";
  #   name = "\${var.matrix_domain}";
  #   type = "A";
  #   ttl = 300;
  #   records = ["\${aws_eip.matrix.public_ip}"];
  # };

  # Outputs
  output.matrix_fqdn = {
    value = "matrix.\${var.matrix_domain}";
    description = "Fully qualified domain name for Matrix server";
  };

  output.turn_fqdn = {
    value = "turn.\${var.matrix_domain}";
    description = "Fully qualified domain name for TURN server";
  };
}
