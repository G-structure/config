# Linux Builder Setup Issues - Resolution Log

## Date: 2025-10-05

This document records all issues encountered while enabling the x86_64 Linux builder alongside the existing aarch64 builder.

---

## Issue #1: x86_64 Builder Not Enabled

**Problem**: The x86_64 Linux builder was disabled by default in the configuration.

**Location**: `nix/modules/darwin/linux-builder.nix:28`

**Root Cause**:
```nix
enableX86_64 = lib.mkOption {
  type = lib.types.bool;
  default = false;  # Disabled by default (slow emulation)
```

**Solution**: Enabled in `hosts/wikigen-mac.nix:31`:
```nix
services.linux-builder.enableX86_64 = true;
```

---

## Issue #2: SSH Key Permission Denied

**Problem**: Builder VMs running as user `wikigen` couldn't read SSH keys in `/etc/nix/` owned by `root:wheel` with mode 600.

**Error**:
```
error: opening file '/private/etc/nix/builder_ed25519': Permission denied
qemu-system-aarch64: -virtfs local,path=,security_model=mapped-xattr,mount_tag=keys:
  cannot initialize fsdev 'keys': failed to open '': No such file or directory
```

**Root Cause**: The flake configured `KEYS=/etc/nix` but the launchd services run as user `wikigen`, not root.

**Solution**: Deploy keys to two locations:
- `/etc/nix/builder_ed25519` (root-owned, mode 600) for nix-daemon
- `~/.nix-linux-builder/builder_ed25519` (user-owned, mode 600) for VMs

Updated `flake.nix:127,150` to use:
```bash
export KEYS=$HOME/.nix-linux-builder
```

---

## Issue #3: SSH Key Invalid Format - Missing Newline

**Problem**: SSH keys were missing trailing newlines, causing "invalid format" errors.

**Error**:
```
Load key "/etc/nix/builder_ed25519": invalid format
```

**Observation**:
```bash
$ sudo cat /etc/nix/builder_ed25519
-----BEGIN OPENSSH PRIVATE KEY-----
...
-----END OPENSSH PRIVATE KEY-----%    # <-- % indicates missing newline
```

**Root Cause**: SOPS YAML literal blocks (`|-`) strip final newlines, and the user directory deployment didn't add them back.

**Solution**: Added `; echo;` to all SOPS extraction commands in `nix/modules/darwin/linux-builder.nix:66,75`:
```bash
{ sudo -u ${userName} sh -c '
  export GNUPGHOME="${userHome}/.gnupg-ledger"
  export SOPS_GPG_EXEC="${pkgs.gnupg}/bin/gpg"
  ${pkgs.sops}/bin/sops -d --extract '["builder/ssh_key_private"]' ${../../secrets/secrets.yaml}
'; echo; } | tee ${userHome}/.nix-linux-builder/builder_ed25519.tmp > /dev/null
```

---

## Issue #4: Shellcheck SC2024 Warning

**Problem**: Build failed with shellcheck warning about sudo not affecting redirects.

**Error**:
```
sudo doesn't affect redirects. Use ..| sudo tee file
SC2024 (warning): sudo doesn't affect redirects.
```

**Root Cause**: Original code used `sudo ... > file` which doesn't work as expected.

**Solution**: Changed to pipe through `tee`:
```bash
sudo -u ${userName} sh -c '...' | tee file.tmp > /dev/null
```

---

## Issue #5: Missing Launchd Service for x86_64 Builder

**Problem**: No launchd service was configured to auto-start the x86_64 builder VM.

**Root Cause**: The module only defined the aarch64 launchd service.

**Solution**: Added conditional x86_64 service in `nix/modules/darwin/linux-builder.nix:96-118`:
```nix
launchd.user.agents.nix-linux-builder-x86_64 = lib.mkIf cfg.enableX86_64 {
  serviceConfig = {
    ProgramArguments = [
      "/bin/sh"
      "-c"
      ''
        cd ${configPath} && \
        exec ${pkgs.nix}/bin/nix run --impure --option builders "" ${configPath}#linux-builder-x86_64
      ''
    ];
    KeepAlive = true;
    RunAtLoad = true;
    StandardErrorPath = "${userHome}/Library/Logs/nix-linux-builder/stderr-x86_64.log";
    StandardOutPath = "${userHome}/Library/Logs/nix-linux-builder/stdout-x86_64.log";
    # ... rest of config
  };
};
```

---

## Issue #6: x86_64 Not in Nix Builders Configuration

**Problem**: The x86_64 builder wasn't added to Nix's remote builders list.

**Root Cause**: The `nix.custom.conf` only listed the aarch64 builder.

**Solution**: Made it conditional in `nix/modules/darwin/linux-builder.nix:66-68`:
```nix
builders = ssh-ng://builder@linux-builder-aarch64 aarch64-linux - 4 1 kvm,big-parallel,nixos-test${
  lib.optionalString cfg.enableX86_64 " ; ssh-ng://builder@linux-builder-x86_64 x86_64-linux - 4 1 kvm,big-parallel,nixos-test"
}
```

---

## Issue #7: SSH Config Using Non-existent Key

**Problem**: x86_64 SSH config referenced `/etc/nix/builder_ed25519_x86` which didn't exist.

**Location**: `nix/modules/darwin-base.nix:57`

**Root Cause**: Originally intended to use separate keys, but only one key was deployed.

**Solution**: Changed to use the same key as aarch64:
```
IdentityFile /etc/nix/builder_ed25519
```

---

## Issue #8: Port Conflicts from Old QEMU Processes

**Problem**: Port 31022 was already bound by a previous QEMU instance.

**Error**:
```
qemu-system-aarch64: -netdev user,id=user.0,hostfwd=tcp::31022-:22,:
  Could not set up host forwarding rule 'tcp::31022-:22'
```

**Solution**: Killed old processes:
```bash
pkill -9 qemu-system-aarch64
```

---

## Issue #9: Corrupted VM Disk Image

**Problem**: The VM disk had filesystem corruption causing boot failures.

**Error**:
```
nixos: Entry 'system.journal' in /var/log/journal/... has an incorrect filetype
nixos: UNEXPECTED INCONSISTENCY; RUN fsck MANUALLY.
/dev/disk/by-label/nixos has unrepaired errors
```

**Root Cause**: Repeated forced terminations of QEMU processes corrupted the disk image at `~/Config/nixos.qcow2`.

**Solution**:
1. Stopped all builders
2. Deleted corrupted disk: `rm -f ~/Config/nixos.qcow2`
3. Restarted builders to create fresh disk images

---

## Issue #10: Missing Trusted Users Configuration

**Problem**: User needed to be explicitly added as a trusted Nix user for builder access.

**Solution**: Added to `nix/modules/darwin/linux-builder.nix:94`:
```nix
environment.etc."nix/nix.custom.conf".text = lib.mkAfter ''
  # ...
  trusted-users = root @admin ${userName}
'';
```

---

## Final Working Configuration

### Ports
- **aarch64 builder**: localhost:31022
- **x86_64 builder**: localhost:31023

### SSH Keys
- **nix-daemon**: `/etc/nix/builder_ed25519` (root:wheel, 600)
- **VMs**: `~/.nix-linux-builder/builder_ed25519` (wikigen:staff, 600)

### Testing
```bash
# Test SSH connections
ssh -p 31022 -i ~/.nix-linux-builder/builder_ed25519 builder@localhost uname -a
ssh -p 31023 -i ~/.nix-linux-builder/builder_ed25519 builder@localhost uname -a

# Test Nix builders
just check-builder

# Restart services
just restart-builder
```

### Justfile Commands Updated
- `restart-builder` - restarts both aarch64 and x86_64
- `restart-user-services` - includes both builders
- `full-rebuild` - rebuilds and restarts both
- `check-builder` - checks both on their ports
- `logs-builder [arch]` - view logs (default: aarch64, or specify x86_64)
- `list-services` - shows status of both builders

---

## Prevention Measures

1. **Always stop VMs gracefully** before system shutdown:
   ```bash
   just restart-builder  # Uses launchctl kickstart which is graceful
   ```

2. **Monitor VM health**:
   ```bash
   just logs-builder        # aarch64 logs
   just logs-builder x86_64 # x86_64 logs
   ```

3. **If disk corruption occurs again**:
   ```bash
   launchctl unload ~/Library/LaunchAgents/org.nixos.nix-linux-builder-*.plist
   rm -f ~/Config/nixos.qcow2
   launchctl load ~/Library/LaunchAgents/org.nixos.nix-linux-builder-*.plist
   ```

4. **Key deployment**: Keys are automatically deployed during `darwin-rebuild switch` via SOPS integration. Both locations are populated atomically.
