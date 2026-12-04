# nixos-bootstrap

Generic, stateless tool to convert remote bare-metal or cloud VPS instances (Debian, Ubuntu, etc.) into a clean, minimal **NixOS 25.11** foundation using `nixos-anywhere` + `disko`.

Once a machine is bootstrapped into NixOS with SSH, Flakes, swap, and recovery console enabled, hand it off to your main configuration repository (e.g. `nix-config`) for day-2 management.

## Design Goals

- **Zero host coupling**: No hostnames, IP addresses, or personal SSH keys are stored in this repository. Per-target values are injected at build time via `--override-input target`.
- **Multi-cloud ready**:
  - `aliyun-ecs`: Alibaba Cloud ECS (UEFI KVM, removable GRUB fallback, `ttyS0` serial console, USTC cache mirror, preserves passwordless `workbench exec` via statically linked `aliyun-service` + `ecs_config_instance_connect`).
  - `generic-vps`: Overseas KVM VPS (BIOS + UEFI hybrid GPT boot, official `cache.nixos.org`, TCP BBR, DHCP via `systemd-networkd`).
  - `generic-vps-uefi`: Overseas KVM VPS (pure UEFI GPT boot, official `cache.nixos.org`, TCP BBR).
- **Apple Silicon friendly**: Builds `x86_64-linux` closures locally inside a cached `linux/amd64` Docker container (works with Kiri, OrbStack, or Docker Desktop), then pushes pre-built `--store-paths` to avoid OOM on small-RAM VPS instances.
- **No private keys in Docker**: Uses a one-time ephemeral deploy key during installation and deletes it immediately after; only your specified SSH public key(s) survive on the installed NixOS system.

## Prerequisites

- Local machine with `just`, `ssh`, and Docker (`linux/amd64` support enabled).
- Optional: 1Password CLI (`op`) if using `--op-key`.
- Target VPS reachable via SSH as `root` (and a cloud disk snapshot taken beforehand for rollback safety).

## Quick Start

### 1. Probe a target host (read-only)

```bash
just probe root@<IP>
# Custom SSH port:
just probe root@<IP> 2222
```

### 2. Pre-build without touching the target host

```bash
just build aliyun-ecs --hostname my-ecs --op-key "SSH Mac Key"
```

### 3. Bootstrap a host into NixOS

```bash
# Alibaba Cloud ECS (UEFI, preserves Workbench passwordless access)
just bootstrap aliyun-ecs root@<IP> \
  --hostname my-ecs \
  --disk /dev/vda \
  --swap 2G \
  --op-key "SSH Mac Key"

# Overseas KVM VPS (BIOS or UEFI, custom disk & swap)
just bootstrap generic-vps root@<IP> \
  --hostname my-vps \
  --disk /dev/sda \
  --swap 2G \
  --ssh-key "ssh-ed25519 AAAA..."
```

After reboot, the script verifies SSH access and prints the new host's `/etc/ssh/ssh_host_ed25519_key.pub` so you can register it for `agenix` and take over day-2 configuration from your main `nix-config` repo.
