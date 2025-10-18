# Shared Resources Composition
# KMS keys, S3 buckets, and other cross-service resources
# Deploy after foundation, before services
{ lib, ... }:

{
  imports = [
    ../shared/kms.nix
    ../shared/s3-artifacts.nix
  ];

  # Note: Each shared module has its own terraform backend:
  # - kms.nix uses shared/kms.tfstate
  # - s3-artifacts.nix uses shared/s3.tfstate
  #
  # To deploy both:
  # 1. Deploy KMS first
  # 2. Deploy S3 second
}
