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

    # Go development
    go           # Go compiler and toolchain
    gopls        # Go language server
    golangci-lint  # Go linter
    delve        # Go debugger
    gotools      # goimports, guru, etc.

    # Media tools
    ffmpeg

    # Ethereum/blockchain development
    foundry  # forge, cast, anvil, chisel
  ];
}
