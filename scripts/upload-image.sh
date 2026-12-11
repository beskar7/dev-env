#!/usr/bin/env bash
# Uploads a raw OS image to the dev boot service, replacing an image of the same name. The boot service stores its
# digest next to it, which make machine reads. Defaults to IMAGE_FILE as IMAGE_NAME.
# Usage: upload-image.sh [FILE [NAME]]
set -euo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

main() {
  local file="${1:-${IMAGE_FILE}}"
  local name="${2:-${IMAGE_NAME}}"
  [[ -f "${file}" ]] || die "no file ${file}, run 'make image' or set FILE"

  require_cluster
  forward_boot_service
  log "uploading ${file} as ${name}"
  local digest
  digest="$(curl -fS --progress-bar -T "${file}" "$(boot_service_url "images/${name}")")" ||
    die "upload failed, see 'kubectl -n ${BOOT_NAMESPACE} logs deployment/boot-service'"
  log "uploaded http://${BOOT_ADDRESS}/images/${name} ${digest}"
}

main "$@"
