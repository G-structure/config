# EC2 Builder #2 - x86_64 NixOS instance on AWS
{ config, pkgs, lib, ... }:

{
  # SOPS secrets for EC2 builder
  sops.secrets."ec2-builder-2/ssh_private_key" = {
    mode = "0600";
    path = "/etc/nix/ec2_builder_2_ed25519";
  };

  # Add EC2 builder to Nix machines file
  environment.etc."nix/machines".text = lib.mkAfter ''
    # EC2 builder #2 (x86_64 Linux)
    # Format: <host> <platforms> <ssh-key> <max-jobs> <speed-factor> <features> <mandatory> <public-key>
    ec2-builder-2 x86_64-linux /etc/nix/ec2_builder_2_ed25519 4 2 nixos-test,big-parallel - -
  '';

  # Generate SSH config for EC2 builder during activation
  system.activationScripts.postActivation.text = lib.mkAfter ''
    # Create EC2 builder #2 SSH config
    mkdir -p /etc/ssh/ssh_config.d
    cat > /etc/ssh/ssh_config.d/103-ec2-builder-2.conf << 'EOF'
Host ec2-builder-2
  User admin
  Hostname 52.40.131.240
  IdentityFile /etc/nix/ec2_builder_2_ed25519
  StrictHostKeyChecking accept-new
  Compression yes
  ServerAliveInterval 60
  ServerAliveCountMax 10
EOF
    chmod 644 /etc/ssh/ssh_config.d/103-ec2-builder-2.conf
    echo "EC2 builder #2 SSH config: admin@52.40.131.240"

    # Fix EC2 builder key permissions
    if [ -f /etc/nix/ec2_builder_2_ed25519 ]; then
      chmod 600 /etc/nix/ec2_builder_2_ed25519
      chown root:wheel /etc/nix/ec2_builder_2_ed25519
    fi
  '';
}
