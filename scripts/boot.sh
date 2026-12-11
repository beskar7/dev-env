#!/usr/bin/env bash
# Installs the dev boot services on the fake provisioning VLAN: dnsmasq (DHCP, TFTP iPXE) and the boot service
# (per-host iPXE scripts from Beskar7, the inspector, OS images). With INSPECTOR_DEV=true it builds
# ${INSPECTOR_DIR} and serves that inspector. Dev only, never shipped. Idempotent.
set -euo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

BOOT_VARS='${BOOT_NAMESPACE} ${BOOT_ADDRESS} ${PROV_PORT} ${DHCP_RANGE_START} ${DHCP_RANGE_END} ${DNSMASQ_IMAGE} ${BOOT_SERVICE_IMAGE} ${INSPECTOR_IMAGE} ${BOOT_IMAGES_SIZE} ${BESKAR7_NAMESPACE} ${BESKAR7_CALLBACK_SERVICE} ${BESKAR7_CALLBACK_PORT}'
BOOT_DEPLOYMENTS=(dnsmasq boot-service)

# Hosts only reach Beskar7 if it advertises the provisioning address, set by scripts/beskar7.sh.
require_callback_address() {
  local args
  args="$(kc -n "${BESKAR7_NAMESPACE}" get deployment "${BESKAR7_DEPLOYMENT}" \
    -o jsonpath='{.spec.template.spec.containers[0].args}')" ||
    die "Beskar7 is not installed in ${BESKAR7_NAMESPACE}, run 'make dev' first"
  [[ "${args}" == *"--bootstrap-url-base=${BESKAR7_URL_BASE}"* ]] ||
    die "Beskar7 does not advertise ${BESKAR7_URL_BASE}, run 'make dev' again"
}

select_inspector() {
  export INSPECTOR_IMAGE="${INSPECTOR_RELEASE_IMAGE}"
  if ! is_true "${INSPECTOR_DEV}"; then
    return
  fi
  require_dir "${INSPECTOR_DIR}" INSPECTOR_DIR
  log "building ${INSPECTOR_DEV_IMAGE} from ${INSPECTOR_DIR}"
  "${DOCKER}" build -t "${INSPECTOR_DEV_IMAGE}" "${INSPECTOR_DIR}"
  load_images "${INSPECTOR_DEV_IMAGE}"
  INSPECTOR_IMAGE="${INSPECTOR_DEV_IMAGE}"
}

build_images() {
  log "building and loading ${DNSMASQ_IMAGE} and ${BOOT_SERVICE_IMAGE}"
  "${DOCKER}" build -q -t "${DNSMASQ_IMAGE}" "${IMAGES_DIR}/dnsmasq" >/dev/null
  "${DOCKER}" build -q -t "${BOOT_SERVICE_IMAGE}" "${BOOT_SOURCE_DIR}" >/dev/null
  load_images "${DNSMASQ_IMAGE}" "${BOOT_SERVICE_IMAGE}"
}

install_boot() {
  log "installing the boot services in ${BOOT_NAMESPACE} on ${BOOT_ADDRESS}, inspector ${INSPECTOR_IMAGE}"
  render "${MANIFESTS_DIR}/boot.yaml" "${BOOT_VARS}" | kc apply --server-side -f -
  local deployment
  for deployment in "${BOOT_DEPLOYMENTS[@]}"; do
    # The dev tags and the dnsmasq ConfigMap change without changing the pod template.
    kc -n "${BOOT_NAMESPACE}" rollout restart "deployment/${deployment}"
    kc -n "${BOOT_NAMESPACE}" rollout status "deployment/${deployment}" --timeout="${WAIT_TIMEOUT}"
  done
}

check_boot() {
  log "checking the boot service on ${BOOT_ADDRESS} from ${KIND_NODE}"
  node_exec curl -fsS --max-time 10 --retry 10 --retry-delay 2 --retry-all-errors -o /dev/null "http://${BOOT_ADDRESS}/boot.ipxe" ||
    die "the boot service does not answer on http://${BOOT_ADDRESS}/boot.ipxe"
}

main() {
  require_cluster
  require_callback_address
  select_inspector
  build_images
  install_boot
  check_boot
  log "boot services ready: DHCP on ${PROV_PORT}, http://${BOOT_ADDRESS}/boot.ipxe, Beskar7 callback ${BESKAR7_URL_BASE}"
}

main "$@"
