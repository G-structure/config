# EC2 ARM remote builder configuration
{ config, pkgs, lib, ... }:
{
  # SOPS secrets for EC2 ARM builder (only if secrets are enabled)
  sops.secrets."ec2-build-arm/ssh_private_key" = lib.mkIf config.sops.enableSecrets {
    mode = "0600";
    path = "/etc/nix/ec2_builder_arm_ed25519";
  };
  sops.secrets."ec2-build-arm/user" = lib.mkIf config.sops.enableSecrets { };
  sops.secrets."ec2-build-arm/address" = lib.mkIf config.sops.enableSecrets { };

  # Declarative Nix machines file (append to existing)
  environment.etc."nix/machines".text = lib.mkAfter ''
    # EC2 ARM remote builder
    # Format: <host> <platforms> <ssh-key> <max-jobs> <speed-factor> <features> <mandatory> <public-key>
    ec2-builder-arm aarch64-linux /etc/nix/ec2_builder_arm_ed25519 1 1 big-parallel,benchmark,kvm - -
  '';

  # Generate SSH config dynamically from SOPS secrets during activation
  system.activationScripts.postActivation.text = lib.mkAfter (lib.optionalString config.sops.enableSecrets ''
    # Create EC2 ARM builder SSH config from SOPS secrets
    if [ -f ${config.sops.secrets."ec2-build-arm/user".path} ] && [ -f ${config.sops.secrets."ec2-build-arm/address".path} ]; then
      EC2_ARM_USER=$(cat ${config.sops.secrets."ec2-build-arm/user".path})
      EC2_ARM_ADDRESS=$(cat ${config.sops.secrets."ec2-build-arm/address".path})

      mkdir -p /etc/ssh/ssh_config.d
      cat > /etc/ssh/ssh_config.d/103-ec2-builder-arm.conf << EOF
Host ec2-builder-arm
  User $EC2_ARM_USER
  Hostname $EC2_ARM_ADDRESS
  IdentityFile /etc/nix/ec2_builder_arm_ed25519
  StrictHostKeyChecking accept-new
  Compression yes
  ServerAliveInterval 60
  ServerAliveCountMax 10
EOF
      chmod 644 /etc/ssh/ssh_config.d/103-ec2-builder-arm.conf
      echo "EC2 ARM builder SSH config: $EC2_ARM_USER@$EC2_ARM_ADDRESS"
    fi

    # Fix EC2 ARM builder key permissions (640 so wheel group can read)
    if [ -f /etc/nix/ec2_builder_arm_ed25519 ]; then
      chmod 640 /etc/nix/ec2_builder_arm_ed25519
      chown root:wheel /etc/nix/ec2_builder_arm_ed25519
    fi
  '');
}
