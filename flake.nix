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
          } // (if system == "aarch64-darwin" then {
            # ARM64 Linux builder for cross-compilation on Apple Silicon
            # This builds natively (aarch64-darwin -> aarch64-linux) so it's fast
            linux-builder-aarch64 =
              let
                baseBuilder = pkgs.darwin.linux-builder.override {
                  modules = [
                    {
                      # Native ARM64 builder - no emulation needed
                      virtualisation.darwin-builder.diskSize = pkgs.lib.mkForce (40 * 1024);
                      virtualisation.darwin-builder.memorySize = pkgs.lib.mkForce (8 * 1024);
                      virtualisation.cores = 6;
                      virtualisation.darwin-builder.hostPort = 31022;
                    }
                  ];
                };
              in pkgs.writeShellScriptBin "create-builder" ''
                # Use pre-deployed SSH keys from ~/.nix-linux-builder
                export KEYS=$HOME/.nix-linux-builder
                exec ${baseBuilder}/bin/create-builder
              '';

            # x86_64 Linux builder with QEMU emulation
            # This is slower due to emulation, build separately after aarch64 builder is running
            linux-builder-x86_64 =
              let
                baseBuilder = pkgs.darwin.linux-builder.override {
                  modules = [
                    {
                      # Enable x86_64 emulation via QEMU binfmt
                      boot.binfmt.emulatedSystems = [ "x86_64-linux" ];

                      virtualisation.darwin-builder.diskSize = pkgs.lib.mkForce (40 * 1024);
                      virtualisation.darwin-builder.memorySize = pkgs.lib.mkForce (8 * 1024);
                      virtualisation.cores = 6;
                      virtualisation.darwin-builder.hostPort = 31023;

                      # Fix Go builds under QEMU emulation
                      # Go's async preemption breaks QEMU TCG, disable it
                      # See: https://github.com/golang/go/issues/36981
                      nix.settings.extra-sandbox-paths = [ "/dev/urandom" ];
                      environment.variables.GODEBUG = "asyncpreemptoff=1";
                    }
                  ];
                };
              in pkgs.writeShellScriptBin "create-builder" ''
                # Use pre-deployed SSH keys from ~/.nix-linux-builder
                export KEYS=$HOME/.nix-linux-builder
                exec ${baseBuilder}/bin/create-builder
              '';
          } else {});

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
          };

          # Apps for documentation
          apps = starlightSetup.apps;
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
              ./nix/modules/darwin/linux-builder.nix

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
        # Build with: nix build .#tf-aws / nix build .#tf-gcp
        # Then: cd result && terraform init && terraform apply
        packages.x86_64-linux.tf-aws = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/aws.nix ];
        };

        packages.x86_64-linux.tf-gcp = terranix.lib.terranixConfiguration {
          system = "x86_64-linux";
          modules = [ ./nix/infra/gcp.nix ];
        };

        packages.aarch64-darwin.tf-aws = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/aws.nix ];
        };

        packages.aarch64-darwin.tf-gcp = terranix.lib.terranixConfiguration {
          system = "aarch64-darwin";
          modules = [ ./nix/infra/gcp.nix ];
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
