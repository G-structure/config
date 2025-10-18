# Foundation-Only Composition
# One-time setup: VPC, subnets, and DNS
# Use this for initial infrastructure deployment
{ lib, ... }:

{
  imports = [
    ../foundation/networking.nix
    ../foundation/dns.nix
  ];

  # Note: Each foundation module has its own terraform backend:
  # - networking.nix uses foundation/network.tfstate
  # - dns.nix uses foundation/dns.tfstate
  #
  # To deploy both:
  # 1. Deploy networking first
  # 2. Deploy DNS second (if you have a domain)
}
