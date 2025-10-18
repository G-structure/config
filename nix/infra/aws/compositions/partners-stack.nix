# Partners Stack Composition
# Cross-account IAM roles for external partners (flashbotsx, etc.)
# State file: services/partners/main.tfstate
{ lib, ... }:

{
  imports = [
    # Cross-account access modules
    ../services/cross-account/flashbotsx-role.nix
    # Add more partner modules here as needed
  ];

  # Note: flashbotsx-role.nix already defines terraform backend
  # If adding more partners, ensure they all use the same state file key
}
