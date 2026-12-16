#!/usr/bin/env bash
# Creates or deletes the boot test machine for MACHINE_HOST with the uploaded image IMAGE_NAME. Its digest comes
# from the boot service, which stores it on upload. Idempotent.
# Usage: machine.sh create|delete
set -euo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

MACHINE_VARS='${HOSTS_NAMESPACE} ${MACHINE_HOST} ${INSPECTOR_URL} ${IMAGE_URL} ${IMAGE_DIGEST}'
DIGEST_SUFFIX=".sha256"
DIGEST_PREFIX="sha256:"
LAYOUT_KAIROS="Kairos"
LAYOUT_GENERIC="Generic"

# image_digest prints the digest the boot service stored for IMAGE_NAME, from its sha256sum format file.
image_digest() {
  local sum
  sum="$(curl -fsS "$(boot_service_url "images/${IMAGE_NAME}${DIGEST_SUFFIX}")")" ||
    die "no ${IMAGE_NAME} on the boot service, run 'make image' first"
  printf '%s%s' "${DIGEST_PREFIX}" "${sum%% *}"
}

# set_layout sets spec.targetImageLayout on the Beskar7Machine, only when it is not the default: Beskar7 releases
# without the field reject it.
set_layout() {
  if [[ "${IMAGE_LAYOUT}" == "${LAYOUT_KAIROS}" ]]; then
    cat
    return
  fi
  "${YQ}" '(select(.kind == "Beskar7Machine") | .spec.targetImageLayout) = strenv(IMAGE_LAYOUT)'
}

create() {
  [[ "${IMAGE_LAYOUT}" == "${LAYOUT_KAIROS}" || "${IMAGE_LAYOUT}" == "${LAYOUT_GENERIC}" ]] ||
    die "LAYOUT must be ${LAYOUT_KAIROS} or ${LAYOUT_GENERIC}, not ${IMAGE_LAYOUT}"
  forward_boot_service
  export IMAGE_URL="http://${BOOT_ADDRESS}/images/${IMAGE_NAME}"
  export IMAGE_DIGEST
  IMAGE_DIGEST="$(image_digest)"
  log "creating machine ${MACHINE_HOST} with ${IMAGE_URL} ${IMAGE_DIGEST}, layout ${IMAGE_LAYOUT}"
  render "${MANIFESTS_DIR}/machine.yaml" "${MACHINE_VARS}" | set_layout | kc apply --server-side -f -
}

delete() {
  log "deleting machine ${MACHINE_HOST}, Beskar7 releases the host"
  # The Machine owns the Beskar7Machine, so deleting it tears both down.
  kc -n "${HOSTS_NAMESPACE}" delete machine "${MACHINE_HOST}" --ignore-not-found --wait --timeout="${WAIT_TIMEOUT}"
}

case "${1:-}" in
  create) require_cluster; create ;;
  delete) require_cluster; delete ;;
  *) die "usage: $(basename "$0") create|delete" ;;
esac
