{
  description = "WikiGen's Nix Configuration - Modular multi-platform setup";

  inputs = {
    # Main nixpkgs (unstable for macOS, as per nix-darwin requirements)
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    # Stable nixpkgs for future NixOS hosts
    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-24.05";

    # nix-darwin for macOS
    darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Home Manager
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # SOPS secrets management
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Flake-parts for better organization
    flake-parts.url = "github:hercules-ci/flake-parts";

    # Cloud and infrastructure inputs
    nixos-generators = {
      url = "github:nix-community/nixos-generators";
      # Let nixos-generators use its own nixpkgs for compatibility
    };

    impermanence = {
      url = "github:nix-community/impermanence";
    };

    # System-manager for non-NixOS Linux deployments
    system-manager = {
      url = "github:numtide/system-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Infrastructure as Code
    terranix = {
      url = "github:terranix/terranix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Go module support
    gomod2nix = {
      url = "github:nix-community/gomod2nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs@{ self, nixpkgs, nixpkgs-stable, darwin, home-manager, sops-nix, flake-parts,
                     nixos-generators, impermanence, system-manager, terranix, gomod2nix, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      # Supported systems
      systems = [
        "aarch64-darwin"   # Apple Silicon Macs
        "x86_64-linux"     # Intel/AMD Linux
        "aarch64-linux"    # ARM Linux
      ];

      perSystem = { system, ... }:
        let
          # Import nixpkgs with overlays
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
            overlays = [
              (import ./nix/overlays/ledger-ssh-agent.nix)
              (import ./nix/overlays/ledger-agent.nix)
              gomod2nix.overlays.default
            ];
          };

          # Stable packages for NixOS
          pkgs-stable = import nixpkgs-stable {
            inherit system;
            config.allowUnfree = true;
          };

          # Starlight documentation setup
          starlightSetup = import ./nix/modules/starlight.nix { inherit pkgs system; };

          # SST + OpenNext shell setup
          sstShellSetup = import ./nix/modules/sst-shell.nix { inherit pkgs system; };

          # Docker images
          dockerImages = import ./nix/packages/docker-images.nix {
            inherit pkgs self system;
          };
        in
        {
          # Packages available via `nix build`
          packages = {
            ai-clis = pkgs.callPackage ./nix/packages/ai-clis.nix { };
            ledger-ssh-agent = pkgs.ledger-ssh-agent;
            ledger-agent = pkgs.ledger-agent;
            default = self.packages.${system}.ai-clis;

            # Docker images (streamLayeredImage for optimization)
            ledger-agent-docker = dockerImages.ledger-agent-docker;
            ai-clis-docker = dockerImages.ai-clis-docker;
            dev-container = dockerImages.dev-container;
          };

          # Development shells
          devShells = {
            default = pkgs.mkShell {
              buildInputs = with pkgs; [
                git
                vim
                curl
                wget
                jq
                yq
              ];
              shellHook = ''
                echo "WikiGen's Nix Dev Environment"
                echo "System: ${system}"
              '';
            };

            # Documentation development shell
            docs = pkgs.mkShell {
              buildInputs = starlightSetup.buildInputs ++ (with pkgs; [
                git
                just
              ]);
              shellHook = starlightSetup.shellHook;
            };

            # SST + OpenNext development shell for Next.js deployments
            sst = pkgs.mkShell {
              buildInputs = sstShellSetup.buildInputs;
              shellHook = sstShellSetup.shellHook;
            };
          };

          # Apps
          apps = starlightSetup.apps // sstShellSetup.apps;
        };

      flake = {
        # Darwin (macOS) configurations
        darwinConfigurations = {
          wikigen-mac = darwin.lib.darwinSystem {
            system = "aarch64-darwin";
            modules = [
              # Base modules
              ./nix/modules/common.nix
              ./nix/modules/darwin-base.nix

              # Darwin-specific modules
              ./nix/modules/darwin/homebrew.nix
              ./nix/modules/darwin/colima.nix
              # ./nix/modules/darwin/linux-builder.nix
              # ./nix/modules/darwin/docker-builder.nix
              ./nix/modules/darwin/ec2-builder.nix
              # ./nix/modules/darwin/ec2-builder-arm.nix  # Temporarily disabled - bootstrap issue
              # ./nix/modules/darwin/ec2-builder-matrix.nix  # TODO: Add ec2-builder-2/ssh_private_key to secrets

              # Profiles
              ./nix/profiles/cloud-cli.nix
              ./nix/profiles/developer.nix

              # SOPS secrets
              ./nix/modules/secrets/sops.nix
              sops-nix.darwinModules.sops

              # Host-specific configuration
              ./hosts/wikigen-mac.nix

              # Home Manager
              home-manager.darwinModules.home-manager
              {
                home-manager.useGlobalPkgs = true;
                home-manager.useUserPackages = true;
                home-manager.backupFileExtension = "backup";
                home-manager.users.wikigen = import ./home/users/wikigen.nix;

                # Apply overlays for home-manager
                nixpkgs.overlays = [
                  (import ./nix/overlays/ledger-ssh-agent.nix)
                  (import ./nix/overlays/ledger-agent.nix)
                ];
              }
            ];
            specialArgs = { inherit self; };
          };

          # No-secrets variant (for quick rebuilds without Ledger)
          wikigen-mac-no-secrets = darwin.lib.darwinSystem {
            system = "aarch64-darwin";
            modules = [
              # Base modules
              ./nix/modules/common.nix
              ./nix/modules/darwin-base.nix

              # Darwin-specific modules
              ./nix/modules/darwin/homebrew.nix
              ./nix/modules/darwin/colima.nix
              ./nix/modules/darwin/ec2-builder.nix
              # ./nix/modules/darwin/ec2-builder-arm.nix  # Temporarily disabled - bootstrap issue

              # Profiles
              ./nix/profiles/cloud-cli.nix
              ./nix/profiles/developer.nix

              # SOPS secrets (disabled)
              ./nix/modules/secrets/sops.nix
              sops-nix.darwinModules.sops
              { sops.enableSecrets = false; }

              # Host-specific configuration
              ./hosts/wikigen-mac.nix

              # Home Manager
              home-manager.darwinModules.home-manager
              {
                home-manager.useGlobalPkgs = true;
                home-manager.useUserPackages = true;
                home-manager.backupFileExtension = "backup";
                home-manager.users.wikigen = import ./home/users/wikigen.nix;

                # Apply overlays for home-manager
                nixpkgs.overlays = [
                  (import ./nix/overlays/ledger-ssh-agent.nix)
                  (import ./nix/overlays/ledger-agent.nix)
                ];
              }
            ];
            specialArgs = { inherit self; };
          };
        };

        # NixOS configurations
        nixosConfigurations = {
          # Linux workstation configuration
          linux-workstation = nixpkgs-stable.lib.nixosSystem {
            system = "x86_64-linux";
            modules = [
              ./nix/modules/common.nix
              ./nix/modules/linux-base.nix
              ./hosts/linux-workstation.nix
            ];
            specialArgs = { inherit self inputs; };
          };
        };

        # Cloud images via nixos-generators
        packages.x86_64-linux = {
          # AWS EC2 AMI
          ec2-image = inputs.nixos-generators.nixosGenerate {
            system = "x86_64-linux";
            format = "amazon";
            modules = [
              ./nix/modules/cloud/ec2-base.nix
              ./hosts/ec2-instance.nix
              { virtualisation.diskSize = 8192; }
            ];
          };

          # AWS EC2 Builder AMI (dedicated Nix builder)
          ec2-builder-image = inputs.nixos-generators.nixosGenerate {
            system = "x86_64-linux";
            format = "amazon";
            modules = [
              inputs.sops-nix.nixosModules.sops
              ./nix/modules/cloud/ec2-base.nix
              ./hosts/ec2-builder.nix
              { virtualisation.diskSize = 102400; }  # 100GB for /nix/store
            ];
          };

          # AWS EC2 Matrix AMI (Matrix homeserver with Synapse)
          ec2-matrix-image = inputs.nixos-generators.nixosGenerate {
            system = "x86_64-linux";
            format = "amazon";
            modules = [
              inputs.sops-nix.nixosModules.sops
              ./nix/modules/cloud/ec2-base.nix
              ./hosts/ec2-matrix.nix
              { virtualisation.diskSize = 51200; }  # 50GB for Matrix, PostgreSQL, media
            ];
          };

          # AWS EC2 ARM Builder AMI (dedicated Nix ARM builder - cross-compiled)
          ec2-builder-arm-image = inputs.nixos-generators.nixosGenerate {
            system = "aarch64-linux";
            format = "amazon";
            modules = [
              inputs.sops-nix.nixosModules.sops
              ./nix/modules/cloud/ec2-base.nix
              ./hosts/ec2-builder-arm.nix
              { virtualisation.diskSize = 102400; }  # 100GB for /nix/store
            ];
          };

          # GCP GCE Image
          gce-image = inputs.nixos-generators.nixosGenerate {
            system = "x86_64-linux";
            format = "gce";
            modules = [
              ./nix/modules/cloud/gce-base.nix
              ./hosts/gce-instance.nix
            ];
          };
        };

        packages.aarch64-linux = {
          # ARM-based EC2 AMI
          ec2-image-arm = inputs.nixos-generators.nixosGenerate {
            system = "aarch64-linux";
            format = "amazon";
            modules = [
              ./nix/modules/cloud/ec2-base.nix
              ./hosts/ec2-instance.nix
              { virtualisation.diskSize = 8192; }
            ];
          };
        };

        # System-manager configurations for non-NixOS Linux
        systemConfigs.default = system-manager.lib.makeSystemConfig {
          modules = [
            ({ config, lib, pkgs, ... }: {
              config = {
                nixpkgs.hostPlatform = "x86_64-linux";
                environment.systemPackages = with pkgs; [
                  git vim curl wget
                ];
              };
            })
          ];
        };

        # Terraform configurations via Terranix
        # Build with: nix build .#tf-aws-* / nix build .#tf-gcp-*
        # Then: cd result && terraform init && terraform apply

        # Legacy: Original monolithic configurations (kept for backward compatibility)
        packages.x86_64-linux.tf-aws = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws.nix ];
        };

        packages.x86_64-linux.tf-aws-builder = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws-builder.nix ];
        };

        packages.x86_64-linux.tf-gcp = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/gcp.nix ];
        };

        # New modular infrastructure (recommended)
        # Foundation layer - individual modules
        packages.x86_64-linux.tf-aws-foundation-network = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws/foundation/networking.nix ];
        };

        packages.x86_64-linux.tf-aws-foundation-dns = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws/foundation/dns.nix ];
        };

        # Foundation layer - combined (just network; DNS is separate due to separate state)
        # Note: Deploy network first, then DNS separately if you have a domain
        packages.x86_64-linux.tf-aws-foundation = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws/foundation/networking.nix ];
        };

        # Shared resources - individual modules
        packages.x86_64-linux.tf-aws-shared-kms = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws/shared/kms.nix ];
        };

        packages.x86_64-linux.tf-aws-shared-s3 = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws/shared/s3-artifacts.nix ];
        };

        # Shared resources - combined (just KMS; S3 is separate due to separate state)
        # Note: Deploy KMS first, then S3 separately if needed
        packages.x86_64-linux.tf-aws-shared = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws/shared/kms.nix ];
        };

        # Service stacks (composition modules)
        packages.x86_64-linux.tf-aws-builder-stack = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws/compositions/builder-stack.nix ];
        };

        packages.x86_64-linux.tf-aws-matrix-stack = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws/compositions/matrix-stack.nix ];
        };

        packages.x86_64-linux.tf-aws-partners-stack = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws/compositions/partners-stack.nix ];
        };

        packages.x86_64-linux.tf-aws-builder-arm-stack = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws/compositions/builder-arm-stack.nix ];
        };

        # macOS (aarch64-darwin) - same configurations
        packages.aarch64-darwin.tf-aws = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws.nix ];
        };

        packages.aarch64-darwin.tf-aws-builder = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws-builder.nix ];
        };

        packages.aarch64-darwin.tf-gcp = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/gcp.nix ];
        };

        # New modular infrastructure (macOS) - individual modules
        packages.aarch64-darwin.tf-aws-foundation-network = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws/foundation/networking.nix ];
        };

        packages.aarch64-darwin.tf-aws-foundation-dns = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws/foundation/dns.nix ];
        };

        # Foundation layer - combined (just network; DNS is separate due to separate state)
        # Note: Deploy network first, then DNS separately if you have a domain
        packages.aarch64-darwin.tf-aws-foundation = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws/foundation/networking.nix ];
        };

        packages.aarch64-darwin.tf-aws-shared-kms = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws/shared/kms.nix ];
        };

        packages.aarch64-darwin.tf-aws-shared-s3 = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws/shared/s3-artifacts.nix ];
        };

        # Shared resources - combined (just KMS; S3 is separate due to separate state)
        # Note: Deploy KMS first, then S3 separately if needed
        packages.aarch64-darwin.tf-aws-shared = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws/shared/kms.nix ];
        };

        packages.aarch64-darwin.tf-aws-builder-stack = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws/compositions/builder-stack.nix ];
        };

        packages.aarch64-darwin.tf-aws-matrix-stack = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws/compositions/matrix-stack.nix ];
        };

        packages.aarch64-darwin.tf-aws-partners-stack = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws/compositions/partners-stack.nix ];
        };

        packages.aarch64-darwin.tf-aws-builder-arm-stack = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws/compositions/builder-arm-stack.nix ];
        };

        # Placeholder for future NixOS configurations
        # nixosConfigurations = {
        #   another-workstation = nixpkgs.lib.nixosSystem {
        #     system = "x86_64-linux";
        #     modules = [
        #       ./nix/modules/common.nix
        #       ./nix/modules/linux-base.nix
        #       ./nix/profiles/cloud-cli.nix
        #       ./nix/profiles/developer.nix
        #       ./hosts/linux-workstation.nix
        #       home-manager.nixosModules.home-manager
        #       {
        #         home-manager.useGlobalPkgs = true;
        #         home-manager.useUserPackages = true;
        #         home-manager.users.wikigen = import ./home/users/wikigen.nix;
        #       }
        #     ];
        #     specialArgs = { inherit self; };
        #   };
        # };

        # Future: Cloud images
        # packages.x86_64-linux.ec2Image = ...
        # packages.x86_64-linux.gceImage = ...
      };
    };
}
