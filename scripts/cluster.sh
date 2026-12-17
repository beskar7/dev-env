#!/usr/bin/env bash
# Creates the cluster of examples/NAME with its uploaded image, and its hosts the first time. The digest comes from
# the boot service, which stores it on upload. Idempotent.
# Usage: cluster.sh kubeadm
set -euo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

CLUSTER_VARS='${TARGET_IMAGE_DIGEST} ${SSH_PUBLIC_KEY}'
DEFAULT_SSH_PUBLIC_KEY_FILE="${HOME}/.ssh/id_ed25519.pub"

# template_image prints the name of the image the cluster template boots.
template_image() {
  local url
  url="$("${YQ}" -N 'select(.kind == "Beskar7MachineTemplate") | .spec.template.spec.targetImageURL' "$1" | sort -u)"
  [[ -n "${url}" && "${url}" != *$'\n'* ]] || die "$1 must use exactly one targetImageURL"
  printf '%s' "${url##*/}"
}

ssh_public_key() {
  if [[ -n "${SSH_PUBLIC_KEY:-}" ]]; then
    printf '%s' "${SSH_PUBLIC_KEY}"
    return
  fi
  [[ -f "${DEFAULT_SSH_PUBLIC_KEY_FILE}" ]] || die "no ${DEFAULT_SSH_PUBLIC_KEY_FILE}, set SSH_PUBLIC_KEY"
  cat "${DEFAULT_SSH_PUBLIC_KEY_FILE}"
}

main() {
  local name="$1" dir="${ROOT_DIR}/examples/$1" image
  image="$(template_image "${dir}/cluster.yaml")"
  export SSH_PUBLIC_KEY TARGET_IMAGE_DIGEST
  SSH_PUBLIC_KEY="$(ssh_public_key)"
  forward_boot_service
  TARGET_IMAGE_DIGEST="$(image_digest "${image}")"
  create_hosts "${dir}" "${name}" "${name}-cp-0"
  kc apply --server-side -f "${dir}/flannel.yaml"
  log "creating cluster ${name} with ${image} ${TARGET_IMAGE_DIGEST}"
  render "${dir}/cluster.yaml" "${CLUSTER_VARS}" | kc apply --server-side -f -
}

case "${1:-}" in
  kubeadm) require_cluster; main "$1" ;;
  *) die "usage: $(basename "$0") kubeadm" ;;
esac
