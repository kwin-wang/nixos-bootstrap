#!/usr/bin/env bash
set -euo pipefail

# Read-only hardware & boot probe for a remote Linux VPS before bootstrapping NixOS.
# Usage: ./scripts/probe.sh root@<host> [ssh-port]

if [ $# -lt 1 ]; then
  echo "Usage: $0 <user@host> [ssh-port]" >&2
  exit 1
fi

TARGET="$1"
SSH_PORT="${2:-22}"

echo "Probing $TARGET (port $SSH_PORT)..."
ssh -p "$SSH_PORT" -o ConnectTimeout=10 "$TARGET" '
  echo "=== HOST ==="
  hostname
  uname -a
  if [ -f /etc/os-release ]; then grep -E "^(PRETTY_NAME|ID)=" /etc/os-release; fi

  echo "=== BOOT MODE ==="
  if [ -d /sys/firmware/efi ]; then
    echo "UEFI (/sys/firmware/efi present)"
  else
    echo "BIOS (no /sys/firmware/efi)"
  fi

  echo "=== MEMORY ==="
  free -h

  echo "=== DISKS ==="
  lsblk -d -o NAME,SIZE,TYPE,MODEL | grep -E "NAME|disk"
  echo "--- partitions ---"
  lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT

  echo "=== NETWORK ==="
  ip -br a
  ip r | head -n 10

  echo "=== CLOUD HINTS ==="
  if systemctl is-active --quiet aliyun.service 2>/dev/null; then
    echo "Detected: Alibaba Cloud ECS (aliyun.service active) -> recommend profile: aliyun-ecs"
  elif [ -d /sys/firmware/efi ]; then
    echo "Detected: Generic UEFI VPS -> recommend profile: generic-vps (or generic-vps-uefi)"
  else
    echo "Detected: Generic BIOS VPS -> recommend profile: generic-vps"
  fi
'
