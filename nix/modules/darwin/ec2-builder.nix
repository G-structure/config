# EC2 remote builder configuration
{ config, pkgs, lib, ... }:
{
  # SOPS secrets for EC2 builder (only if secrets are enabled)
  sops.secrets."ec2-build/ssh_private_key" = lib.mkIf config.sops.enableSecrets {
    mode = "0640";
    path = "/etc/nix/ec2_builder_ed25519";
  };
  sops.secrets."ec2-build/user" = lib.mkIf config.sops.enableSecrets { };
  sops.secrets."ec2-build/address" = lib.mkIf config.sops.enableSecrets { };

  # Declarative Nix machines file
  environment.etc."nix/machines".text = ''
    # EC2 remote builder (x86_64 + ARM via cross-compilation)
    # Format: <host> <platforms> <ssh-key> <max-jobs> <speed-factor> <features> <mandatory> <public-key>
    ec2-builder x86_64-linux,aarch64-linux /etc/nix/ec2_builder_ed25519 1 1 big-parallel,benchmark,kvm - -
  '';

  # Generate SSH config dynamically from SOPS secrets during activation
  system.activationScripts.postActivation.text = lib.mkAfter (lib.optionalString config.sops.enableSecrets ''
    # Create EC2 builder SSH config from SOPS secrets
    if [ -f ${config.sops.secrets."ec2-build/user".path} ] && [ -f ${config.sops.secrets."ec2-build/address".path} ]; then
      EC2_USER=$(cat ${config.sops.secrets."ec2-build/user".path})
      EC2_ADDRESS=$(cat ${config.sops.secrets."ec2-build/address".path})

      mkdir -p /etc/ssh/ssh_config.d
      cat > /etc/ssh/ssh_config.d/102-ec2-builder.conf << EOF
Host ec2-builder
  User $EC2_USER
  Hostname $EC2_ADDRESS
  IdentityFile /etc/nix/ec2_builder_ed25519
  StrictHostKeyChecking accept-new
  Compression yes
  ServerAliveInterval 60
  ServerAliveCountMax 10
EOF
      chmod 644 /etc/ssh/ssh_config.d/102-ec2-builder.conf
      echo "EC2 builder SSH config: $EC2_USER@$EC2_ADDRESS"
    fi

    # Fix EC2 builder key permissions (640 so wheel group can read)
    if [ -f /etc/nix/ec2_builder_ed25519 ]; then
      chmod 640 /etc/nix/ec2_builder_ed25519
      chown root:wheel /etc/nix/ec2_builder_ed25519
    fi
  '');

  # Ensure Nix uses the builder
  environment.etc."nix/nix.custom.conf".text = lib.mkAfter ''
    # EC2 builder configuration
    builders-use-substitutes = true
  '';
}
