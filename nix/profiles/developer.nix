# Developer tools profile
# Common development utilities
{ config, pkgs, lib, ... }:
{
  environment.systemPackages = with pkgs; [
    # Data manipulation
    jq
    yq

    # File management
    tree

    # Build tools
    just

    # Python tools
    uv

    # Media tools
    ffmpeg

    # Ethereum/blockchain development
    foundry  # forge, cast, anvil, chisel
  ];
}
