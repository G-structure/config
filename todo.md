todo.md
export GNUPGHOME=~/.gnupg-ledger

The useage of sops in the nix/modules/darwin/linux-builder.nix for the ssh key is very hacky

document how the ssh works in coomit 8e90ff7a475cf39a66c4efbe10cc796291ce67c4


---

Perfect! Now here's how to set
  everything up:

  Setup Instructions

  1. Add your Etherscan API key to
  SOPS secrets:

  # If you don't have a
  secrets.yaml file yet, copy the
  example
  cp
  nix/secrets/secrets.yaml.example
  nix/secrets/secrets.yaml

  # Edit and add your real
  Etherscan API key
  # (Your Ledger will prompt for
  confirmation within 10 seconds)
  sops nix/secrets/secrets.yaml

  In the SOPS editor, add:

  foundry:
    etherscan_api_key:
  "YOUR_ACTUAL_ETHERSCAN_API_KEY"

  2. Apply the configuration:

  darwin-rebuild switch --flake
  .#wikigen-mac

  This will:
  - Install Foundry (forge, cast,
  anvil, chisel) via the developer
  profile
  - Decrypt and install the
  Etherscan API key to /run/secrets
  /foundry/etherscan_api_key
  - Generate
  ~/.config/foundry/foundry.toml
  with:
    - RPC endpoints for Frame, Base
   mainnet, and Base Sepolia
    - Your Etherscan API key for
  contract verification
    - Default Foundry profile
  settings

  3. Verify the setup:

  # Check Foundry is installed
  forge --version
  cast --version
  anvil --version
  chisel --version

  # Check foundry.toml was
  generated
  cat
  ~/.config/foundry/foundry.toml

  # Test RPC connection (requires
  Frame running on localhost:1248)
  chainid     # alias for: cast
  chain-id --rpc-url frame
  accounts    # alias for: cast rpc
   eth_accounts --rpc-url frame

  What This Does

  SOPS Secret: The Etherscan API
  key is encrypted at rest using
  your Ledger GPG key in
  nix/secrets/secrets.yaml. During
  system activation, SOPS decrypts
  it to /run/secrets/foundry/ethers
  can_api_key (requires Ledger
  connected).

  Home Manager Activation: A home
  activation script reads the
  decrypted secret and generates
  ~/.config/foundry/foundry.toml
  with your API key embedded.

  Shell Aliases: Two convenient
  aliases are added:
  - chainid - quickly check what
  chain Frame is connected to
  - accounts - list accounts
  available via Frame

  Getting an Etherscan API Key

  If you don't have one yet:

  1. Sign up at
  https://etherscan.io/register
  2. Go to
  https://etherscan.io/myapikey
  3. Create a new API key (free
  tier works)
  4. The same key works for
  Base/Basescan (they use
  compatible APIs)

  The configuration is ready! Let
  me know if you want to adjust the
   RPC endpoints or add any other
  Foundry settings.

  ---

  erfect! Now you need to:

    1. Import this module in your
    hosts/wikigen-mac.nix:
    imports = [
      ../nix/modules/darwin/matrix-builder.nix
    ];
    2. Add the Matrix SSH key to SOPS
    (nix/secrets/secrets.yaml):
    sops nix/secrets/secrets.yaml
    2. Add:
    matrix-build:
      ssh_private_key: |
        -----BEGIN OPENSSH PRIVATE KEY-----
        <your private key content>
        -----END OPENSSH PRIVATE KEY-----
    3. Rebuild your system:
    darwin-rebuild switch --flake
    .#wikigen-mac

    This approach is cleaner because it's a
    separate module that can be
    enabled/disabled independently.

   Better! Now it's just ec2-builder-2, a
    generic second EC2 builder.

    Next steps:

    1. Import in hosts/wikigen-mac.nix
    2. Add SSH key to SOPS under
    ec2-builder-2/ssh_private_key
    3. Run darwin-rebuild switch --flake
    .#wikigen-mac

    Then you'll have both EC2 builders
    available:
    - ec2-builder - primary multi-arch builder
    - ec2-builder-2 - x86_64 builder
    (44.233.183.104)
