#!/usr/bin/env bash
set -euo pipefail

# Bootstrap a remote non-NixOS Linux host (Alibaba Cloud ECS or overseas VPS)
# into a clean minimal NixOS 25.11 installation using Kiri/Docker (linux/amd64)
# + nixos-anywhere --store-paths.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILDER_IMAGE="${NIXOS_BUILDER_IMAGE:-nixos-amd64-builder:cached}"
KEXEC_URL="${NIXOS_KEXEC_URL:-https://github.com/nix-community/nixos-images/releases/download/nixos-25.11/nixos-kexec-installer-noninteractive-x86_64-linux.tar.gz}"
CACHE_DIR="$REPO_ROOT/.cache"

usage() {
  cat <<'EOF'
Usage:
  bootstrap.sh <profile> <root@host> [options]

Profiles:
  aliyun-ecs        Alibaba Cloud ECS (UEFI, USTC mirror, preserves Workbench)
  generic-vps       Overseas KVM VPS (BIOS+UEFI hybrid boot, official cache, BBR)
  generic-vps-uefi  Overseas KVM VPS (pure UEFI boot, official cache, BBR)

Options:
  --hostname <name>       Target NixOS hostname (default: nixos)
  --disk <dev>            Target root disk device (default: /dev/vda)
  --swap <size>           Swap partition size, e.g. 2G or 0 to disable (default: 2G)
  --port <port>           SSH port of the target host (default: 22)
  --ssh-key <pubkey>      SSH public key to authorize for root (repeatable)
  --op-key <title>        Fetch SSH public key from 1Password CLI (`op`)
  --op-vault <vault>      1Password vault for --op-key (default: SSH)
  --china-mirror          Use USTC Nix binary cache mirror during kexec install
  --no-china-mirror       Force official cache.nixos.org during kexec install
  --build-only            Only build closure in Docker; do NOT touch target host
  --yes                   Skip interactive confirmation before wiping target disk
  -h, --help              Show this help
EOF
}

if [ $# -lt 1 ] || [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  usage
  exit 0
fi

PROFILE="$1"
shift

TARGET_SSH=""
if [ $# -gt 0 ] && [[ "$1" != --* ]]; then
  TARGET_SSH="$1"
  shift
fi

HOSTNAME_VAL="nixos"
DISK_DEV="/dev/vda"
SWAP_SIZE="2G"
SSH_PORT="22"
OP_KEY=""
OP_VAULT="SSH"
CHINA_MIRROR=""
BUILD_ONLY=0
ASSUME_YES=0
SSH_KEYS=()

while [ $# -gt 0 ]; do
  case "$1" in
    --hostname) HOSTNAME_VAL="$2"; shift 2 ;;
    --disk) DISK_DEV="$2"; shift 2 ;;
    --swap) SWAP_SIZE="$2"; shift 2 ;;
    --port) SSH_PORT="$2"; shift 2 ;;
    --ssh-key) SSH_KEYS+=("$2"); shift 2 ;;
    --op-key) OP_KEY="$2"; shift 2 ;;
    --op-vault) OP_VAULT="$2"; shift 2 ;;
    --china-mirror) CHINA_MIRROR="1"; shift ;;
    --no-china-mirror) CHINA_MIRROR="0"; shift ;;
    --build-only) BUILD_ONLY=1; shift ;;
    --yes) ASSUME_YES=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage; exit 1 ;;
  esac
done

case "$PROFILE" in
  aliyun-ecs|generic-vps|generic-vps-uefi) ;;
  *) echo "Unknown profile: $PROFILE (expected: aliyun-ecs | generic-vps | generic-vps-uefi)" >&2; exit 1 ;;
esac

if [ -z "$CHINA_MIRROR" ]; then
  if [ "$PROFILE" = "aliyun-ecs" ]; then
    CHINA_MIRROR="1"
  else
    CHINA_MIRROR="0"
  fi
fi

if [ -n "$OP_KEY" ]; then
  echo "Reading public key '$OP_KEY' from 1Password vault '$OP_VAULT'..."
  OP_PUBKEY="$(op item get "$OP_KEY" --vault "$OP_VAULT" --fields "public key" | tr -d '\r')"
  if [ -z "$OP_PUBKEY" ]; then
    echo "Failed to fetch public key from 1Password." >&2
    exit 1
  fi
  SSH_KEYS+=("$OP_PUBKEY")
fi

if [ "${#SSH_KEYS[@]}" -eq 0 ]; then
  echo "Error: at least one SSH public key is required (--ssh-key or --op-key) to avoid lockout." >&2
  exit 1
fi

if [ "$BUILD_ONLY" -eq 0 ] && [ -z "$TARGET_SSH" ]; then
  echo "Error: <root@host> is required unless --build-only is set." >&2
  exit 1
fi

mkdir -p "$CACHE_DIR"
WORK_DIR="$(mktemp -d "$CACHE_DIR/work.XXXXXX")"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

# Generate ephemeral target override input (keeps repo 100% clean and pure).
mkdir -p "$WORK_DIR/target"
{
  echo "{"
  printf '  hostName = "%s";\n' "$HOSTNAME_VAL"
  printf '  disk = "%s";\n' "$DISK_DEV"
  printf '  swapSize = "%s";\n' "$SWAP_SIZE"
  echo "  sshAuthorizedKeys = ["
  for k in "${SSH_KEYS[@]}"; do
    printf '    "%s"\n' "$k"
  done
  echo "  ];"
  echo "}"
} > "$WORK_DIR/target/default.nix"

ensure_builder_image() {
  if docker image inspect "$BUILDER_IMAGE" >/dev/null 2>&1; then
    return 0
  fi

  echo "Bootstrapping local linux/amd64 Nix builder image ($BUILDER_IMAGE)..."
  local cid="nixos-bootstrap-init-$$"
  docker rm -f "$cid" >/dev/null 2>&1 || true
  docker run --name "$cid" --platform linux/amd64 debian:bookworm-slim sh -eu -c '
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq --no-install-recommends curl ca-certificates xz-utils git openssh-client
    mkdir -p -m 0755 /nix /etc/nix
    cat >/etc/nix/nix.conf <<EOF
experimental-features = nix-command flakes
build-users-group =
sandbox = false
filter-syscalls = false
substituters = https://mirrors.ustc.edu.cn/nix-channels/store https://cache.nixos.org
trusted-public-keys = cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=
EOF
    USER=root HOME=/root sh -c "curl -fsSL https://nixos.org/nix/install | sh -s -- --no-daemon"
  '
  docker commit "$cid" "$BUILDER_IMAGE" >/dev/null
  docker rm -f "$cid" >/dev/null
}

ensure_builder_image

echo "Building NixOS closure for profile '$PROFILE' (hostname=$HOSTNAME_VAL, disk=$DISK_DEV, swap=$SWAP_SIZE)..."
BUILD_CONTAINER="nixos-bootstrap-build-$$"
docker rm -f "$BUILD_CONTAINER" >/dev/null 2>&1 || true

BUILD_OUT="$(
  docker run --name "$BUILD_CONTAINER" --platform linux/amd64 \
    -v "$REPO_ROOT:/work/repo:ro" \
    -v "$WORK_DIR/target:/work/target:ro" \
    "$BUILDER_IMAGE" sh -eu -c "
      NIX_BIN=\$(ls -1 /nix/store/*-nix-*/bin/nix | head -n 1)
      export PATH=\"\$(dirname \"\$NIX_BIN\"):\$PATH\"
      nix build \
        --accept-flake-config \
        --print-out-paths \
        --no-link \
        --override-input target path:/work/target \
        path:/work/repo#nixosConfigurations.${PROFILE}.config.system.build.diskoScript \
        path:/work/repo#nixosConfigurations.${PROFILE}.config.system.build.toplevel
    "
)"

# Persist newly fetched store paths back into the cached builder image.
docker commit "$BUILD_CONTAINER" "$BUILDER_IMAGE" >/dev/null
docker rm -f "$BUILD_CONTAINER" >/dev/null

DISKO_PATH="$(printf '%s\n' "$BUILD_OUT" | sed -n '1p')"
TOPLEVEL_PATH="$(printf '%s\n' "$BUILD_OUT" | sed -n '2p')"

echo ""
echo "Built store paths:"
echo "  disko:    $DISKO_PATH"
echo "  toplevel: $TOPLEVEL_PATH"

docker run --rm --platform linux/amd64 "$BUILDER_IMAGE" sh -eu -c "
  NIX_BIN=\$(ls -1 /nix/store/*-nix-*/bin/nix | head -n 1)
  \"\$NIX_BIN\" path-info -Sh '$DISKO_PATH' '$TOPLEVEL_PATH'
"

if [ "$BUILD_ONLY" -eq 1 ]; then
  echo ""
  echo "Build-only mode complete. Target host was NOT modified."
  exit 0
fi

echo ""
echo "=================================================================="
echo "  WARNING: DESTRUCTIVE OPERATION"
echo "  Target:   $TARGET_SSH (port $SSH_PORT)"
echo "  Profile:  $PROFILE"
echo "  Hostname: $HOSTNAME_VAL"
echo "  Disk:     $DISK_DEV (WILL BE WIPED AND REPARTITIONED)"
echo "  Swap:     $SWAP_SIZE"
echo "  Keys:     ${#SSH_KEYS[@]} SSH public key(s) authorized for root"
echo "=================================================================="

if [ "$ASSUME_YES" -ne 1 ]; then
  read -r -p "Type 'yes' to wipe $DISK_DEV on $TARGET_SSH and install NixOS: " CONFIRM
  if [ "$CONFIRM" != "yes" ]; then
    echo "Aborted."
    exit 1
  fi
fi

# Pre-download kexec tarball locally so slow/China-mainland hosts don't time out fetching GitHub.
mkdir -p "$CACHE_DIR"
KEXEC_TARBALL="$CACHE_DIR/nixos-kexec-installer-noninteractive-x86_64-linux.tar.gz"
if [ ! -s "$KEXEC_TARBALL" ]; then
  echo "Downloading NixOS 25.11 kexec installer tarball to .cache/..."
  curl -fsSL -o "$KEXEC_TARBALL.tmp" "$KEXEC_URL"
  mv "$KEXEC_TARBALL.tmp" "$KEXEC_TARBALL"
fi

# Generate an ephemeral one-time deploy key so personal private keys never enter Docker.
ssh-keygen -q -t ed25519 -N "" -f "$WORK_DIR/deploy_key" -C "nixos-bootstrap-ephemeral"
DEPLOY_PUBKEY="$(cat "$WORK_DIR/deploy_key.pub")"

echo "Authorizing ephemeral deploy key on $TARGET_SSH..."
ssh -p "$SSH_PORT" "$TARGET_SSH" "mkdir -p /root/.ssh && chmod 700 /root/.ssh && printf '%s\n' '$DEPLOY_PUBKEY' >> /root/.ssh/authorized_keys && chmod 600 /root/.ssh/authorized_keys"

echo "Booting $TARGET_SSH into NixOS kexec installer..."
scp -P "$SSH_PORT" -i "$WORK_DIR/deploy_key" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
  "$KEXEC_TARBALL" "$TARGET_SSH:/tmp/nixos-kexec.tar.gz"
ssh -p "$SSH_PORT" -i "$WORK_DIR/deploy_key" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$TARGET_SSH" \
  "mkdir -p /tmp/kexec && tar -xzf /tmp/nixos-kexec.tar.gz -C /tmp/kexec && /tmp/kexec/kexec/run"

echo "Waiting for $TARGET_SSH kexec environment to come up..."
sleep 8
for i in $(seq 1 30); do
  if ssh -p "$SSH_PORT" -i "$WORK_DIR/deploy_key" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o BatchMode=yes "$TARGET_SSH" "test -e /etc/NIXOS" 2>/dev/null; then
    break
  fi
  sleep 4
done

if [ "$CHINA_MIRROR" = "1" ]; then
  echo "Configuring USTC Nix mirror on kexec environment..."
  ssh -p "$SSH_PORT" -i "$WORK_DIR/deploy_key" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$TARGET_SSH" '
    cp -L /etc/nix/nix.conf /tmp/nix.conf.new
    sed -i "s|^substituters =.*|substituters = https://mirrors.ustc.edu.cn/nix-channels/store https://cache.nixos.org/|" /tmp/nix.conf.new
    printf "http2 = false\nhttp-connections = 8\n" >> /tmp/nix.conf.new
    rm -f /etc/nix/nix.conf
    mv /tmp/nix.conf.new /etc/nix/nix.conf
    systemctl restart nix-daemon 2>/dev/null || true
  '
fi

echo "Partitioning disk, installing NixOS from cached builder, and rebooting..."
docker run --rm --platform linux/amd64 \
  -v "$WORK_DIR:/work/tmp:ro" \
  "$BUILDER_IMAGE" sh -eu -c "
    NIX_BIN=\$(ls -1 /nix/store/*-nix-*/bin/nix | head -n 1)
    export PATH=\"\$(dirname \"\$NIX_BIN\"):\$PATH\"
    install -m 0600 /work/tmp/deploy_key /tmp/deploy_key
    export NIX_SSHOPTS=\"-p '$SSH_PORT' -i /tmp/deploy_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null\"

    nix copy --no-check-sigs --substitute-on-destination --to 'ssh-ng://$TARGET_SSH' '$DISKO_PATH'
    ssh \$NIX_SSHOPTS '$TARGET_SSH' '$DISKO_PATH'

    # First pass pulls upstream packages via target mirror (fast inbound); second pass pushes any fallback paths directly from local cache.
    nix copy --no-check-sigs --substitute-on-destination --to 'ssh-ng://$TARGET_SSH?remote-store=local%3Froot%3D/mnt' '$TOPLEVEL_PATH' \
      || nix copy --no-check-sigs --to 'ssh-ng://$TARGET_SSH?remote-store=local%3Froot%3D/mnt' '$TOPLEVEL_PATH'

    ssh \$NIX_SSHOPTS '$TARGET_SSH' \"nixos-install --no-root-passwd --no-channel-copy --system '$TOPLEVEL_PATH' && sync && (sleep 2 && umount -R /mnt; reboot) </dev/null >/dev/null 2>&1 &\"
  "

TARGET_HOST="${TARGET_SSH#*@}"
echo ""
echo "Waiting for $TARGET_SSH to boot into NixOS..."
ssh-keygen -R "$TARGET_HOST" >/dev/null 2>&1 || true
if [ "$SSH_PORT" != "22" ]; then
  ssh-keygen -R "[$TARGET_HOST]:$SSH_PORT" >/dev/null 2>&1 || true
fi

for i in $(seq 1 30); do
  if ssh -p "$SSH_PORT" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=5 -o BatchMode=yes "$TARGET_SSH" true 2>/dev/null; then
    break
  fi
  sleep 5
done

echo ""
echo "=== Verification on newly installed NixOS ==="
ssh -p "$SSH_PORT" -o StrictHostKeyChecking=accept-new -o BatchMode=yes "$TARGET_SSH" '
  echo "Hostname: $(hostname)"
  grep PRETTY_NAME /etc/os-release
  echo "--- Memory & Swap ---"
  free -h
  echo "--- Disks ---"
  lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT
  echo "--- Host SSH Ed25519 Public Key (for agenix / nix-secrets) ---"
  cat /etc/ssh/ssh_host_ed25519_key.pub
'
