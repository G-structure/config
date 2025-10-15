# AWS Infrastructure with NixOS Builder
# This combines the base AWS infrastructure with KMS and builder resources
{ lib, ... }:

{
  imports = [
    ./aws.nix      # Base AWS infrastructure (VPC, subnets, etc.)
    ./kms.nix      # KMS key for SOPS
    ./builder.nix  # Builder EC2 instance and IAM
  ];
}
