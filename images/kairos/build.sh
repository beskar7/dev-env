#!/usr/bin/env bash
# Build a boot-active Kairos raw disk from ./Dockerfile, the OS image the dev hosts get, and boot it with QEMU.
#
#   ./build.sh          build the OS image and raw disk (skips steps that are up to date)
#   ./build.sh run      boot the raw disk in QEMU, all output in this terminal
#   ./build.sh all      build, then run
#   RESET_VM=1 ./build.sh run   throw away the VM disk and boot fresh
#   AURORABOOT_EXTRA_ARGS="" ./build.sh   build without the default single-image flags
#
# Re-running is safe: unchanged inputs are detected and reused.
set -euo pipefail

WORK_DIR="${WORK_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
DOCKERFILE="${DOCKERFILE:-$WORK_DIR/Dockerfile}"
OS_IMAGE="${OS_IMAGE:-beskar7-dev/kairos-ubuntu-kubeadm:dev}"
AURORABOOT_IMAGE="${AURORABOOT_IMAGE:-auroraboot:boot-active}"
# auroraboot with boot-active raw disks, built from its checkout in GOPATH.
AURORABOOT_SRC="${AURORABOOT_SRC:-$(go env GOPATH | cut -d: -f1)/src/github.com/kairos/auroraboot}"
REBUILD_AURORABOOT="${REBUILD_AURORABOOT:-0}"
# Extra auroraboot flags, split on whitespace; defaults to a single-image disk without COS_RECOVERY.
AURORABOOT_EXTRA_ARGS="${AURORABOOT_EXTRA_ARGS---set disk.no_recovery=true --set disk.state_slots=1}"

MODEL="${MODEL:-generic}"
KUBERNETES_VERSION="${KUBERNETES_VERSION:-v1.34.1}"
COREDNS_VERSION="${COREDNS_VERSION:-v1.12.4}"
PROXY_AGENT_VERSION="${PROXY_AGENT_VERSION:-v0.34.0}"

VM_DISK_SIZE="${VM_DISK_SIZE:-10G}"
VM_MEMORY="${VM_MEMORY:-4096}"
VM_CPUS="${VM_CPUS:-2}"
VM_SSH_PORT="${VM_SSH_PORT:-2222}"
RESET_VM="${RESET_VM:-0}"
OVMF_CODE="${OVMF_CODE:-/usr/share/edk2/ovmf/OVMF_CODE.fd}"
OVMF_VARS="${OVMF_VARS:-/usr/share/edk2/ovmf/OVMF_VARS.fd}"

# Bump when the build steps change so existing raw disks get rebuilt.
BUILD_REV="2"
ROOTFS_DIR="$WORK_DIR/rootfs"
OUT_DIR="$WORK_DIR/out"
RAW_DISK="$OUT_DIR/kairos.raw"
RAW_STAMP="$RAW_DISK.stamp"
VM_DIR="$WORK_DIR/vm"
VM_OVERLAY="$VM_DIR/disk.qcow2"
VM_VARS="$VM_DIR/vars.fd"
VM_STAMP="$VM_DIR/disk.stamp"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

require() {
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || die "missing required command: $cmd"
  done
}

image_id() { docker image inspect --format '{{.Id}}' "$1" 2>/dev/null || true; }

# Stale rootfs dirs are root-owned from the tar extraction.
cleanup_rootfs() {
  [[ -e "$ROOTFS_DIR" ]] && sudo rm -rf "$ROOTFS_DIR"
  return 0
}

build_auroraboot() {
  if [[ "$REBUILD_AURORABOOT" != "1" && -n "$(image_id "$AURORABOOT_IMAGE")" ]]; then
    log "auroraboot image $AURORABOOT_IMAGE present, reusing (REBUILD_AURORABOOT=1 to rebuild)"
    return
  fi
  [[ -f "$AURORABOOT_SRC/Dockerfile" ]] || die "auroraboot source not found at $AURORABOOT_SRC, clone https://github.com/kairos-io/AuroraBoot (v0.29.0 or later) there or set AURORABOOT_SRC"
  log "building $AURORABOOT_IMAGE from $AURORABOOT_SRC"
  docker build -t "$AURORABOOT_IMAGE" "$AURORABOOT_SRC"
}

build_os_image() {
  [[ -f "$DOCKERFILE" ]] || die "Dockerfile not found: $DOCKERFILE"
  log "building OS image $OS_IMAGE (docker layer cache makes this fast when unchanged)"
  docker build -f "$DOCKERFILE" \
    --build-arg MODEL="$MODEL" \
    --build-arg KUBERNETES_VERSION="$KUBERNETES_VERSION" \
    --build-arg COREDNS_VERSION="$COREDNS_VERSION" \
    --build-arg PROXY_AGENT_VERSION="$PROXY_AGENT_VERSION" \
    -t "$OS_IMAGE" "$(dirname "$DOCKERFILE")"

  log "checking serial console setup inside the image"
  docker run --rm --entrypoint /bin/sh "$OS_IMAGE" -c \
    'grep -q "set kernelcmd=\"\$baseCmd \$baseExtraConsole " /etc/cos/bootargs.cfg && systemctl is-enabled serial-getty@ttyS0.service >/dev/null' \
    || die "image lacks the ttyS0 console fix (bootargs.cfg order or serial-getty@ttyS0)"
}

build_raw_disk() {
  local stamp
  stamp="$BUILD_REV $(image_id "$OS_IMAGE") $(image_id "$AURORABOOT_IMAGE") $AURORABOOT_EXTRA_ARGS"
  if [[ -f "$RAW_DISK" && -f "$RAW_STAMP" && "$(cat "$RAW_STAMP")" == "$stamp" ]]; then
    log "raw disk up to date: $RAW_DISK"
    return
  fi

  log "exporting rootfs of $OS_IMAGE"
  cleanup_rootfs
  mkdir -p "$ROOTFS_DIR" "$OUT_DIR"
  rm -f "$OUT_DIR"/*.raw "$RAW_STAMP"
  local cid
  cid="$(docker create "$OS_IMAGE")"
  if ! docker export "$cid" | sudo tar -x -C "$ROOTFS_DIR"; then
    docker rm -f "$cid" >/dev/null
    die "exporting rootfs failed"
  fi
  docker rm -f "$cid" >/dev/null
  # docker export adds this marker; it makes systemd in the booted OS think it runs in a container
  sudo rm -f "$ROOTFS_DIR/.dockerenv"

  local extra_args=()
  read -r -a extra_args <<< "$AURORABOOT_EXTRA_ARGS"
  log "building boot-active raw disk with $AURORABOOT_IMAGE ${AURORABOOT_EXTRA_ARGS}"
  # Share the host /dev so loop devices the build creates show up in the container
  docker run --rm --privileged \
    -v /dev:/dev \
    -v "$ROOTFS_DIR":/rootfs \
    -v "$OUT_DIR":/artifacts \
    "$AURORABOOT_IMAGE" --debug \
    --set disk.raw=true --set disk.boot_active=true \
    --set disable_netboot=true --set disable_http_server=true \
    --set state_dir=/artifacts --set container_image=dir:/rootfs \
    "${extra_args[@]}"

  local produced
  produced="$(sudo find "$OUT_DIR" -maxdepth 1 -name 'kairos-*.raw' | head -n1)"
  [[ -n "$produced" ]] || die "auroraboot did not produce a raw disk in $OUT_DIR"
  sudo mv "$produced" "$RAW_DISK"
  sudo chown "$(id -u):$(id -g)" "$RAW_DISK"
  sudo find "$OUT_DIR" -mindepth 1 -maxdepth 1 ! -name "$(basename "$RAW_DISK")" -exec rm -rf {} +
  echo "$stamp" > "$RAW_STAMP"
  cleanup_rootfs

  log "partition table:"
  sgdisk -p "$RAW_DISK" 2>/dev/null | sed -n '/^Number/,$p' || true
}

prepare_vm() {
  [[ -f "$RAW_DISK" && -f "$RAW_STAMP" ]] || die "no raw disk yet, run ./build.sh first"
  mkdir -p "$VM_DIR"
  local stamp
  stamp="$(cat "$RAW_STAMP")"
  if [[ "$RESET_VM" == "1" || ! -f "$VM_OVERLAY" || ! -f "$VM_STAMP" || "$(cat "$VM_STAMP")" != "$stamp" ]]; then
    # A VM disk smaller than the image silently cuts off its last partitions (STATE)
    local raw_bytes vm_bytes
    raw_bytes="$(stat -c %s "$RAW_DISK")"
    vm_bytes="$(numfmt --from=iec "${VM_DISK_SIZE%B}")"
    if (( vm_bytes < raw_bytes )); then
      die "VM_DISK_SIZE=$VM_DISK_SIZE is smaller than the image ($(numfmt --to=iec "$raw_bytes")); use at least that, e.g. VM_DISK_SIZE=$(( raw_bytes / 1024**3 + 3 ))G"
    fi
    log "creating fresh VM disk ($VM_DISK_SIZE overlay on $RAW_DISK, original stays untouched)"
    rm -f "$VM_OVERLAY" "$VM_VARS"
    qemu-img create -q -f qcow2 -F raw -b "$RAW_DISK" "$VM_OVERLAY" "$VM_DISK_SIZE"
    echo "$stamp" > "$VM_STAMP"
  else
    log "reusing existing VM disk $VM_OVERLAY (RESET_VM=1 to start fresh)"
  fi
  [[ -f "$VM_VARS" ]] || cp "$OVMF_VARS" "$VM_VARS"
}

run_vm() {
  require qemu-system-x86_64 qemu-img
  [[ -f "$OVMF_CODE" && -f "$OVMF_VARS" ]] || die "OVMF firmware not found ($OVMF_CODE / $OVMF_VARS)"
  prepare_vm
  log "booting (login kairos/kairos, ssh -p $VM_SSH_PORT kairos@localhost, quit with Ctrl+A then X)"
  exec qemu-system-x86_64 \
    -machine q35,accel=kvm -cpu host -smp "$VM_CPUS" -m "$VM_MEMORY" \
    -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
    -drive if=pflash,format=raw,file="$VM_VARS" \
    -drive if=virtio,format=qcow2,file="$VM_OVERLAY" \
    -nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:"$VM_SSH_PORT"-:22 \
    -nographic
}

build_all() {
  require docker sudo sgdisk
  build_auroraboot
  build_os_image
  build_raw_disk
  log "done: $RAW_DISK  (boot it with: $0 run)"
}

case "${1:-build}" in
  build) build_all ;;
  run) run_vm ;;
  all) build_all; run_vm ;;
  *) die "usage: $0 [build|run|all]" ;;
esac
