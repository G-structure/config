# AWS Foundation: DNS Layer
# Route 53 hosted zones for domain management
# Rarely changes; usually one-time setup per domain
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
      key = "foundation/dns.tfstate";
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
        Layer = "foundation";
      };
    };
  };

  # Variables for domain configuration
  variable = {
    primary_domain = {
      type = "string";
      description = "Primary domain name (e.g., example.com)";
      default = null;
    };

    enable_dnssec = {
      type = "bool";
      default = false;
      description = "Enable DNSSEC signing for the hosted zone";
    };
  };

  # Route 53 Hosted Zone (only if domain specified)
  # Uncomment and configure when you have a domain
  # resource.aws_route53_zone.primary = {
  #   name = "\${var.primary_domain}";
  #   comment = "Managed by Terraform";
  #
  #   tags = {
  #     Name = "primary-zone";
  #   };
  # };

  # Outputs
  # output.primary_zone_id = {
  #   value = "\${aws_route53_zone.primary.zone_id}";
  #   description = "Route 53 hosted zone ID";
  # };
  #
  # output.primary_zone_name_servers = {
  #   value = "\${aws_route53_zone.primary.name_servers}";
  #   description = "Name servers for the hosted zone";
  # };
}
