# Production Full Stack Composition
# All services combined - for reference only
# In practice, deploy each stack independently with separate state files
{ lib, ... }:

{
  imports = [
    # Foundation layer
    ../foundation/networking.nix
    ../foundation/dns.nix

    # Shared resources
    ../shared/kms.nix
    ../shared/s3-artifacts.nix

    # Services
    ../services/builder/iam.nix
    ../services/builder/security-group.nix
    ../services/builder/compute.nix

    ../services/matrix/iam.nix
    ../services/matrix/security-group.nix
    ../services/matrix/compute.nix
    ../services/matrix/dns.nix

    # Partners
    ../services/cross-account/flashbotsx-role.nix
  ];

  # WARNING: This composition is for reference only!
  # Each module defines its own terraform backend.
  # Deploying this would create multiple state files.
  #
  # Recommended approach: Deploy each stack separately:
  # - nix build .#tf-aws-foundation
  # - nix build .#tf-aws-shared
  # - nix build .#tf-aws-builder
  # - nix build .#tf-aws-matrix
  # - nix build .#tf-aws-partners
}
