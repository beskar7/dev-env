#!/usr/bin/env bash
# Creates or deletes the fake bare metal hosts: VMs with Redfish BMCs, enrolled in Beskar7 as PhysicalHosts unless
# ENROLL=false. Idempotent.
# Usage: hosts.sh create|delete
set -euo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

HOST_VARS='${HOSTS_NAMESPACE} ${HOST_NAME} ${DISK} ${BMC_USERNAME} ${BMC_PASSWORD}'
VM_VARS='${HOSTS_NAMESPACE} ${HOST_NAME} ${CPU} ${MEMORY} ${MAC} ${NAD_NAME}'
PHYSICALHOST_VARS='${HOSTS_NAMESPACE} ${HOST_NAME} ${MAC}'
PHYSICALHOST_CRD="physicalhosts.infrastructure.cluster.x-k8s.io"
NAD_VARS='${NAD_NAME} ${HOSTS_NAMESPACE} ${SWITCH_BRIDGE} ${PROV_VLAN}'
PART_OF_SELECTOR="app.kubernetes.io/part-of=beskar7-dev-env"

create() {
  log "creating ${COUNT} fake hosts in ${HOSTS_NAMESPACE}"
  render "${MANIFESTS_DIR}/provisioning-nad.yaml" "${NAD_VARS}" | kc apply --server-side -f -

  local i
  for ((i = 0; i < COUNT; i++)); do
    export HOST_NAME="${HOST_PREFIX}-${i}"
    export MAC
    MAC="$(printf '02:00:00:00:00:%02x' "${i}")"
    create_vm
    render "${MANIFESTS_DIR}/host.yaml" "${HOST_VARS}" | kc apply --server-side -f -
    enroll
  done

  log "fake hosts:"
  kc -n "${HOSTS_NAMESPACE}" get virtualmachines,virtualmachinebmcs
  if is_true "${ENROLL}"; then
    kc -n "${HOSTS_NAMESPACE}" get physicalhosts
  fi
}

enroll() {
  if ! is_true "${ENROLL}"; then
    return
  fi
  # Forced, to take over a host enrolled by hand.
  render "${MANIFESTS_DIR}/physicalhost.yaml" "${PHYSICALHOST_VARS}" | kc apply --server-side --force-conflicts -f -
}

# create_vm creates the host's VM once: after that its BMC owns runStrategy, the host's power.
create_vm() {
  if kc -n "${HOSTS_NAMESPACE}" get virtualmachine "${HOST_NAME}" >/dev/null 2>&1; then
    return
  fi
  render "${MANIFESTS_DIR}/host-vm.yaml" "${VM_VARS}" | kc create -f -
}

delete() {
  log "deleting fake hosts in ${HOSTS_NAMESPACE}"
  # PhysicalHosts first, so Beskar7 releases the hosts while their BMCs still answer.
  if kc get crd "${PHYSICALHOST_CRD}" >/dev/null 2>&1; then
    kc -n "${HOSTS_NAMESPACE}" delete physicalhosts -l "${PART_OF_SELECTOR}" --ignore-not-found --wait \
      --timeout="${WAIT_TIMEOUT}"
  fi
  kc -n "${HOSTS_NAMESPACE}" delete virtualmachinebmcs -l "${PART_OF_SELECTOR}" --ignore-not-found --wait
  kc -n "${HOSTS_NAMESPACE}" delete virtualmachines,persistentvolumeclaims,secrets -l "${PART_OF_SELECTOR}" \
    --ignore-not-found --wait
}

case "${1:-}" in
  create) require_cluster; create ;;
  delete) require_cluster; delete ;;
  *) die "usage: $(basename "$0") create|delete" ;;
esac
