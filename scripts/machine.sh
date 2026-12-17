#!/usr/bin/env bash
# Creates or deletes the boot test machine of examples/machine with the uploaded image IMAGE_NAME, and its host
# the first time. The digest comes from the boot service, which stores it on upload. Idempotent.
# Usage: machine.sh create|delete
set -euo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

MACHINE_DIR="${ROOT_DIR}/examples/machine"
MACHINE_NAMESPACE="machine"
MACHINE_NAME="machine-0"
MACHINE_VARS='${INSPECTOR_URL} ${IMAGE_URL} ${IMAGE_DIGEST}'
LAYOUT_KAIROS="Kairos"
LAYOUT_GENERIC="Generic"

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
  IMAGE_DIGEST="$(image_digest "${IMAGE_NAME}")"
  create_hosts "${MACHINE_DIR}" "${MACHINE_NAMESPACE}" "${MACHINE_NAME}"
  log "creating machine ${MACHINE_NAME} with ${IMAGE_URL} ${IMAGE_DIGEST}, layout ${IMAGE_LAYOUT}"
  render "${MACHINE_DIR}/machine.yaml" "${MACHINE_VARS}" | set_layout | kc apply --server-side -f -
}

delete() {
  log "deleting machine ${MACHINE_NAME}, Beskar7 releases the host"
  # The Machine owns the Beskar7Machine, so deleting it tears both down.
  kc -n "${MACHINE_NAMESPACE}" delete machine "${MACHINE_NAME}" --ignore-not-found --wait --timeout="${WAIT_TIMEOUT}"
}

case "${1:-}" in
  create) require_cluster; create ;;
  delete) require_cluster; delete ;;
  *) die "usage: $(basename "$0") create|delete" ;;
esac
