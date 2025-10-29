# Declarative Colima configuration for macOS
# Manages Colima VM lifecycle via launchd and provides declarative configuration
{ config, pkgs, lib, ... }:

with lib;

let
  cfg = config.services.colima;

  # Generate colima.yaml configuration
  colimaConfig = {
    cpu = cfg.cpu;
    disk = cfg.disk;
    memory = cfg.memory;
    arch = cfg.arch;
    runtime = cfg.runtime;

    # Kubernetes configuration (disabled by default)
    kubernetes = {
      enabled = cfg.kubernetes.enable;
      version = cfg.kubernetes.version;
    };

    # Docker configuration
    docker = cfg.dockerConfig;

    # VM type (vz for macOS Virtualization Framework)
    vmType = cfg.vmType;

    # Mount configuration
    mounts = cfg.mounts;

    # Network configuration
    network = {
      address = cfg.network.address;
    };
  };

  colimaYaml = pkgs.writeText "colima.yaml" (builtins.toJSON colimaConfig);
in
{
  options.services.colima = {
    enable = mkEnableOption "Colima container runtime";

    profile = mkOption {
      type = types.str;
      default = "default";
      description = "Colima profile name";
    };

    cpu = mkOption {
      type = types.int;
      default = 4;
      description = "Number of CPUs allocated to the VM";
    };

    memory = mkOption {
      type = types.int;
      default = 8;
      description = "Memory in GiB allocated to the VM";
    };

    disk = mkOption {
      type = types.int;
      default = 100;
      description = "Disk size in GiB for the VM";
    };

    arch = mkOption {
      type = types.str;
      default = "aarch64";
      description = "Architecture of the VM (aarch64, x86_64, or host)";
    };

    runtime = mkOption {
      type = types.str;
      default = "docker";
      description = "Container runtime (docker or containerd)";
    };

    vmType = mkOption {
      type = types.str;
      default = "vz";
      description = "VM type (vz for Virtualization.framework or qemu)";
    };

    kubernetes = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = "Enable Kubernetes cluster";
      };

      version = mkOption {
        type = types.str;
        default = "v1.28.3+k3s2";
        description = "Kubernetes version";
      };
    };

    dockerConfig = mkOption {
      type = types.attrs;
      default = {};
      description = "Docker daemon configuration";
    };

    mounts = mkOption {
      type = types.listOf types.attrs;
      default = [
        {
          location = "~";
          writable = true;
        }
      ];
      description = "Directories to mount into the VM";
    };

    network = {
      address = mkOption {
        type = types.bool;
        default = true;
        description = "Assign reachable IP address to VM";
      };
    };

    autoStart = mkOption {
      type = types.bool;
      default = true;
      description = "Automatically start Colima on login";
    };

    logDirectory = mkOption {
      type = types.str;
      default = "${config.users.users.${config.system.primaryUser}.home}/Library/Logs/colima";
      description = "Directory for Colima logs";
    };
  };

  config = mkIf cfg.enable {
    # Ensure Colima is installed via Homebrew
    homebrew.brews = [
      "lima"
      "colima"
      "docker"
      "docker-compose"
      "docker-buildx"  # Docker Buildx plugin for multi-platform builds
    ];

    # Create launchd service for Colima lifecycle management
    launchd.user.agents.colima = mkIf cfg.autoStart {
      serviceConfig = {
        ProgramArguments = [
          "/bin/sh"
          "-c"
          ''
            # Ensure Colima is available
            export PATH="/opt/homebrew/bin:$PATH"

            # Cleanup function for zombie processes and locks
            cleanup_colima() {
              # Kill zombie lima processes
              pkill -9 -f "limactl usernet" 2>/dev/null || true
              pkill -9 -f "colima daemon" 2>/dev/null || true

              # Remove stale socket files
              rm -f "$HOME/.colima/_lima/${cfg.profile}/ha.sock" 2>/dev/null || true

              # Wait for processes to clean up
              sleep 2
            }

            # Check if instance exists
            if ! /opt/homebrew/bin/colima list 2>&1 | grep -q "${cfg.profile}"; then
              # Clean up before creating new instance
              cleanup_colima

              # Create new instance with configuration
              /opt/homebrew/bin/colima start ${cfg.profile} \
                --cpu ${toString cfg.cpu} \
                --memory ${toString cfg.memory} \
                --disk ${toString cfg.disk} \
                --arch ${cfg.arch} \
                --runtime ${cfg.runtime} \
                --vm-type ${cfg.vmType} \
                ${optionalString (!cfg.network.address) "--network-address=false"} \
                ${optionalString cfg.kubernetes.enable "--kubernetes --kubernetes-version=${cfg.kubernetes.version}"}
            else
              # Start existing instance
              if ! /opt/homebrew/bin/colima status ${cfg.profile} &>/dev/null; then
                # Check for disk lock errors in logs
                if tail -5 "$HOME/.colima/_lima/${cfg.profile}/ha.stderr.log" 2>/dev/null | grep -q "disk.*in use\|attach disk"; then
                  echo "Detected disk lock, cleaning up and recreating instance..."
                  cleanup_colima
                  # Force delete and recreate the instance
                  /opt/homebrew/bin/colima delete -f ${cfg.profile} 2>/dev/null || true
                  sleep 2
                  /opt/homebrew/bin/colima start ${cfg.profile} \
                    --cpu ${toString cfg.cpu} \
                    --memory ${toString cfg.memory} \
                    --disk ${toString cfg.disk} \
                    --arch ${cfg.arch} \
                    --runtime ${cfg.runtime} \
                    --vm-type ${cfg.vmType} \
                    ${optionalString (!cfg.network.address) "--network-address=false"} \
                    ${optionalString cfg.kubernetes.enable "--kubernetes --kubernetes-version=${cfg.kubernetes.version}"}
                else
                  /opt/homebrew/bin/colima start ${cfg.profile}
                fi
              fi
            fi
          ''
        ];
        RunAtLoad = true;
        KeepAlive = {
          SuccessfulExit = false;
          Crashed = true;
        };
        StandardOutPath = "${cfg.logDirectory}/stdout.log";
        StandardErrorPath = "${cfg.logDirectory}/stderr.log";
        EnvironmentVariables = {
          PATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin";
        };
        ProcessType = "Background";
        ThrottleInterval = 30; # Wait 30s between restart attempts
      };
    };

    # Create log directory activation script
    system.activationScripts.postActivation.text = mkAfter ''
      mkdir -p ${cfg.logDirectory}
      chown ${config.system.primaryUser} ${cfg.logDirectory}
    '';

    # Set Docker socket environment variable
    environment.variables = {
      DOCKER_HOST = "unix://${config.users.users.${config.system.primaryUser}.home}/.colima/${cfg.profile}/docker.sock";
    };
  };
}
