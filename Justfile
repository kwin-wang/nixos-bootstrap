# nixos-bootstrap command runner
set positional-arguments
set shell := ["bash", "-euo", "pipefail", "-c"]

default:
  @just --list

# Format all Nix files with alejandra
fmt:
  nix fmt .

# Evaluate all bootstrap profiles (works on macOS without a Linux builder)
check:
  #!/usr/bin/env bash
  set -euo pipefail
  tmp=$(python3 -c 'import os, tempfile; print(os.path.realpath(tempfile.mkdtemp()))')
  trap 'rm -rf "$tmp"' EXIT
  cat >"$tmp/default.nix" <<'EOF'
  {
    hostName = "check-host";
    disk = "/dev/vda";
    swapSize = "2G";
    sshAuthorizedKeys = ["ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMockKeyForEvalCheckOnlyDoNotUse000000000000 check@eval"];
  }
  EOF
  for p in aliyun-ecs generic-vps generic-vps-uefi; do
    printf "Evaluating %-18s -> " "$p"
    nix eval --accept-flake-config --raw --override-input target "path:$tmp" ".#nixosConfigurations.$p.config.system.build.toplevel.drvPath"
    echo ""
  done

# Read-only SSH probe of a remote VPS (hardware, BIOS/UEFI, disk, network)
probe target port='22':
  ./scripts/probe.sh "$1" "$2"

# Pre-build a profile in Kiri/Docker (linux/amd64) without touching any remote host
# Example: just build aliyun-ecs --hostname tailscale-derp --op-key "SSH Mac Key"
build profile *args:
  ./scripts/bootstrap.sh "$1" --build-only "${@:2}"

# Wipe and bootstrap a remote VPS into minimal NixOS 25.11
# Example: just bootstrap aliyun-ecs root@<ip> --hostname my-host --op-key "SSH Mac Key"
bootstrap profile target *args:
  ./scripts/bootstrap.sh "$@"

# Update flake inputs
up:
  nix flake update
