# Terranix helper library
# Common functions and patterns for infrastructure modules
{ lib }:

{
  # Remote state management helpers
  remoteState = import ./remote-state.nix { inherit lib; };

  # Standard tagging for AWS resources
  mkTags = { name, service ? null, environment ? "production", ... }@args:
    {
      Name = name;
      Environment = environment;
      ManagedBy = "terraform";
      Owner = "wikigen";
    } // lib.optionalAttrs (service != null) {
      Service = service;
    } // (builtins.removeAttrs args [ "name" "service" "environment" ]);

  # Build a security group rule for a standard port
  mkSGRule = { type, from_port, to_port, protocol, cidr_blocks, description, security_group_id }:
    {
      inherit type from_port to_port protocol cidr_blocks security_group_id description;
    };

  # Common backend configuration for S3
  mkS3Backend = { key, bucket ? "wikigen-terraform-state", region ? "us-west-2" }:
    {
      terraform.backend.s3 = {
        inherit bucket key region;
        encrypt = true;
        use_lockfile = true;  # Terraform 1.10+ native S3 locking
      };
    };
}
