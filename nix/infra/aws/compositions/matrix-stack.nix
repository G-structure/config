# Matrix Stack Composition
# Combines Matrix homeserver service modules for complete deployment
# State file: services/matrix/main.tfstate
{ lib, ... }:

{
  imports = [
    # Matrix service modules
    ../services/matrix/iam.nix
    ../services/matrix/security-group.nix
    ../services/matrix/compute.nix
    ../services/matrix/dns.nix
  ];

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
      key = "services/matrix/main.tfstate";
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
        Service = "matrix";
      };
    };
  };
}
