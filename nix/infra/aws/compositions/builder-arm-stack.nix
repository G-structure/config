# Builder ARM Stack Composition
# Combines ARM builder service modules for complete deployment
# State file: services/builder-arm/main.tfstate
{ lib, ... }:

{
  imports = [
    # ARM Builder service modules
    ../services/builder-arm/iam.nix
    ../services/builder-arm/security-group.nix
    ../services/builder-arm/compute.nix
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
      key = "services/builder-arm/main.tfstate";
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
        Service = "nix-builder-arm";
        Architecture = "aarch64";
      };
    };
  };
}
