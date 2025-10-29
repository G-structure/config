# WikiGen's home-manager configuration
{ config, pkgs, lib, ... }:
{
  imports = [
    ../../nix/profiles/hardware-security.nix
  ];

  home.stateVersion = "24.11";

  # Shell configuration
  programs.zsh = {
    enable = true;
    enableCompletion = true;
  };

  # Git configuration
  programs.git = {
    enable = true;
    userName = "Luc Chartier";
    userEmail = "luc@distorted.media";
  };

  # SSH configuration for linux-builder
  programs.ssh = {
    enable = true;
    matchBlocks = {
      "linux-builder" = {
        hostname = "localhost";
        port = 31022;
        user = "builder";
        identityFile = "/etc/nix/builder_ed25519";
        extraOptions = {
          StrictHostKeyChecking = "no";
          UserKnownHostsFile = "/dev/null";
        };
      };
    };
  };

  # Tmux configuration
  programs.tmux = {
    enable = true;
    terminal = "screen-256color";
    historyLimit = 10000;
    mouse = true;
    extraConfig = ''
      # Enable true color support
      set -ga terminal-overrides ",xterm-256color:Tc"

      # Start window numbering at 1
      set -g base-index 1
      setw -g pane-base-index 1

      # Renumber windows sequentially after closing any of them
      set -g renumber-windows on
    '';
  };

  # Zellij configuration
  programs.zellij = {
    enable = true;
    enableZshIntegration = true;
  };

  # Foundry configuration with Etherscan API key from SOPS
  home.activation.foundryConfig = lib.hm.dag.entryAfter ["writeBoundary"] ''
    # Generate foundry.toml with Etherscan API key from SOPS
    FOUNDRY_DIR="$HOME/.config/foundry"
    FOUNDRY_TOML="$FOUNDRY_DIR/foundry.toml"
    ETHERSCAN_KEY_FILE="/run/secrets/foundry/etherscan_api_key"

    # Create foundry config directory
    $DRY_RUN_CMD mkdir -p "$FOUNDRY_DIR"

    # Generate foundry.toml with API key from SOPS secret
    if [ -f "$ETHERSCAN_KEY_FILE" ]; then
      ETHERSCAN_API_KEY=$(cat "$ETHERSCAN_KEY_FILE")
      $DRY_RUN_CMD cat > "$FOUNDRY_TOML" <<EOF
[rpc_endpoints]
frame        = "http://127.0.0.1:1248"         # tunneled Frame RPC
base         = "https://mainnet.base.org"
base_sepolia = "https://sepolia.base.org"

[profile.default]
src = "src"
out = "out"
libs = ["lib"]
optimizer = true
optimizer_runs = 200
evm_version = "paris"

# Etherscan/Basescan API configuration
[etherscan]
base         = { key = "$ETHERSCAN_API_KEY" }
base_sepolia = { key = "$ETHERSCAN_API_KEY" }
EOF
    else
      echo "Warning: Etherscan API key not found at $ETHERSCAN_KEY_FILE"
      echo "foundry.toml will be created without API key"
      $DRY_RUN_CMD cat > "$FOUNDRY_TOML" <<EOF
[rpc_endpoints]
frame        = "http://127.0.0.1:1248"         # tunneled Frame RPC
base         = "https://mainnet.base.org"
base_sepolia = "https://sepolia.base.org"

[profile.default]
src = "src"
out = "out"
libs = ["lib"]
optimizer = true
optimizer_runs = 200
evm_version = "paris"

# Etherscan/Basescan API configuration (add key via SOPS)
# [etherscan]
# base         = { key = "YOUR_API_KEY_HERE" }
# base_sepolia = { key = "YOUR_API_KEY_HERE" }
EOF
    fi
  '';

  # Add Foundry shell aliases
  programs.zsh.shellAliases = lib.mkMerge [
    (pkgs.lib.mkIf pkgs.stdenv.isDarwin {
      git-agent = "ledger-agent wikigen@wikigens-MacBook-Pro -- git";
      ssh-agent = "ledger-agent wikigen@wikigens-MacBook-Pro -- ssh";
    })
    {
      # Foundry aliases
      chainid = "cast chain-id --rpc-url frame";
      accounts = "cast rpc eth_accounts --rpc-url frame";

      # Force use of Nix-managed Claude Code (with MCP servers)
      claude = "${config.programs.claude-code.finalPackage}/bin/claude";
    }
  ];

  # Claude Code configuration
  programs.claude-code = {
    enable = true;

    # MCP Servers configuration
    mcpServers = {
      # Zellij MCP Server - for terminal workspace management
      zellij = {
        command = "node";
        args = [ "${config.home.homeDirectory}/Projects/zellij-mcp-server/dist/index.js" ];
      };

      # Example: Filesystem MCP Server (uncomment to enable)
      # filesystem = {
      #   command = "npx";
      #   args = [ "-y" "@modelcontextprotocol/server-filesystem" "${config.home.homeDirectory}/Documents" ];
      # };

      # Example: GitHub MCP Server (uncomment to enable)
      # github = {
      #   command = "npx";
      #   args = [ "-y" "@modelcontextprotocol/server-github" ];
      #   env = {
      #     GITHUB_PERSONAL_ACCESS_TOKEN = "your_token_here";
      #   };
      # };
    };

    # Global Claude Code settings (written to ~/.claude/settings.json)
    settings = {
      # Co-authoring
      includeCoAuthoredBy = true;

      # Cleanup
      cleanupPeriodDays = 30;

      # Environment variables for Claude Code sessions
      env = {
        # Add any session-wide environment variables here
      };

      # Hooks - Run commands in response to Claude Code events
      hooks = {
        # Notification when Claude needs input (requires Zellij)
        Notification = [
          {
            matcher = "*";
            hooks = [
              {
                type = "command";
                command = "${config.home.homeDirectory}/.local/bin/zellij-notify.sh 'Claude Code' 'Awaiting your input'";
                timeout = 5;
              }
            ];
          }
        ];
      };

      # Permissions configuration
      permissions = {
        # Permission mode: "default", "acceptEdits", "plan", "bypassPermissions"
        defaultMode = "default";

        # Allow specific operations without prompting
        allow = [
          # Git operations
          "Bash(git status:*)"
          "Bash(git diff:*)"
          "Bash(git log:*)"

          # Build and test
          "Bash(npm run test:*)"
          "Bash(npm run build:*)"
          "Bash(just:*)"

          # Nix operations
          "Bash(nix build:*)"
          "Bash(nix flake:*)"
          "Bash(nix-store:*)"

          # Tree for directory exploration
          "Bash(tree:*)"
          "Bash(ls:*)"
        ];

        # Ask for confirmation on these operations
        ask = [
          "Bash(git push:*)"
          "Bash(darwin-rebuild:*)"
          "WebFetch(domain:*)"
        ];

        # Deny dangerous operations
        deny = [
          # Dangerous system commands
          "Bash(rm -rf:*)"
          "Bash(sudo:*)"
          "Bash(format:*)"
          "Bash(dd:*)"

          # Network tools (use WebFetch instead)
          "Bash(curl:*)"
          "Bash(wget:*)"

          # Sensitive files
          "Read(.env)"
          "Read(./secrets/**)"
          "Read(~/.ssh/id_*)"
          "Edit(.env)"
          "Edit(./secrets/**)"
        ];

        # Additional directories Claude Code can access
        additionalDirectories = [
          # Add paths outside the working directory if needed
        ];
      };
    };
  };
}
