{ pkgs, system }:

let
  # Use Node 20 LTS as required by Next.js 15 and SST
  nodejs = pkgs.nodejs_20;
in
{
  buildInputs = with pkgs; [
    # Node.js runtime and package manager
    nodejs

    # AWS CLI for SST deployments
    awscli2

    # Build tools
    git

    # Utilities
    jq
    yq
    curl
    wget
  ];

  shellHook = ''
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  SST + OpenNext Development Shell"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo "  Node.js:  $(node --version)"
    echo "  npm:      $(npm --version)"
    echo "  AWS CLI:  $(aws --version 2>&1 | head -n1)"
    echo ""
    echo "  System:   ${system}"
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo "Getting Started:"
    echo "  1. Enable Corepack for pnpm: corepack enable"
    echo "  2. Initialize project:        pnpm create sst"
    echo "  3. Start dev mode:            pnpm sst dev"
    echo "  4. Deploy to AWS:             pnpm sst deploy"
    echo ""
    echo "Using with Next.js:"
    echo "  • Next.js 15+ requires Node 18.18.0+ (you have Node 20 ✓)"
    echo "  • SST automatically uses OpenNext under the hood"
    echo "  • Configure in sst.config.ts"
    echo ""
    echo "Example SST commands:"
    echo "  pnpm sst dev      - Start local dev mode"
    echo "  pnpm sst deploy   - Deploy to AWS"
    echo "  pnpm sst remove   - Remove all resources"
    echo "  pnpm sst shell    - Open shell with linked resources"
    echo ""

    # Enable Corepack by default (for pnpm)
    corepack enable 2>/dev/null || true

    # Set AWS SDK to load config from environment
    export AWS_SDK_LOAD_CONFIG=1

    # Ensure GNUPGHOME is set for SOPS/secrets if needed
    if [ -d "$HOME/.gnupg-ledger" ]; then
      export GNUPGHOME="$HOME/.gnupg-ledger"
    fi
  '';

  # Apps for running common SST/Next.js commands
  apps = {
    sst-dev = {
      type = "app";
      program = "${pkgs.writeShellScript "sst-dev" ''
        #!/usr/bin/env bash
        set -e
        cd "''${1:-.}"
        if [ ! -f "package.json" ]; then
          echo "Error: No package.json found in current directory"
          exit 1
        fi
        exec ${nodejs}/bin/pnpm sst dev
      ''}";
    };

    sst-deploy = {
      type = "app";
      program = "${pkgs.writeShellScript "sst-deploy" ''
        #!/usr/bin/env bash
        set -e
        cd "''${1:-.}"
        if [ ! -f "package.json" ]; then
          echo "Error: No package.json found in current directory"
          exit 1
        fi
        exec ${nodejs}/bin/pnpm sst deploy
      ''}";
    };

    nextjs-dev = {
      type = "app";
      program = "${pkgs.writeShellScript "nextjs-dev" ''
        #!/usr/bin/env bash
        set -e
        cd "''${1:-.}"
        if [ ! -f "package.json" ]; then
          echo "Error: No package.json found in current directory"
          exit 1
        fi
        exec ${nodejs}/bin/pnpm dev
      ''}";
    };
  };
}
