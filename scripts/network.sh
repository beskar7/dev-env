#!/usr/bin/env bash
# Installs the L2 provisioning network on the kind dev cluster: Open vSwitch, ovs-cni and Multus, and a bridge with the
# node's port on the provisioning VLAN. Idempotent.
set -euo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

MULTUS_URL="https://raw.githubusercontent.com/k8snetworkplumbingwg/multus-cni/${MULTUS_VERSION}/deployments/multus-daemonset-thick.yml"
SWITCH_VARS='${SWITCH_NAMESPACE} ${OVS_IMAGE} ${OVS_CNI_VERSION}'

load_ovs_module() {
  if node_exec grep -q '^openvswitch ' /proc/modules; then
    return
  fi
  log "loading the openvswitch kernel module through ${KIND_NODE}"
  node_exec modprobe openvswitch ||
    die "could not load the openvswitch module from the kind node, run 'sudo modprobe openvswitch' on the host and retry"
}

install_switch() {
  log "building and loading ${OVS_IMAGE}"
  "${DOCKER}" build -q -t "${OVS_IMAGE}" "${IMAGES_DIR}/ovs" >/dev/null
  load_images "${OVS_IMAGE}"

  log "installing Open vSwitch and ovs-cni in ${SWITCH_NAMESPACE}"
  render "${MANIFESTS_DIR}/switch.yaml" "${SWITCH_VARS}" | kc apply --server-side -f -
  kc -n "${SWITCH_NAMESPACE}" rollout status deployment/openvswitch --timeout="${WAIT_TIMEOUT}"
  kc -n "${SWITCH_NAMESPACE}" rollout status daemonset/ovs-cni --timeout="${WAIT_TIMEOUT}"

  log "installing Multus ${MULTUS_VERSION}"
  kc apply --server-side -f "${MULTUS_URL}"
  kc -n kube-system rollout status daemonset/kube-multus-ds --timeout="${WAIT_TIMEOUT}"
}

configure_bridge() {
  log "configuring bridge ${SWITCH_BRIDGE} with ${PROV_PORT} (VLAN ${PROV_VLAN}, ${PROV_GATEWAY_CIDR})"
  local ovs=(kc -n "${SWITCH_NAMESPACE}" exec deployment/openvswitch -c ovs-vswitchd --)
  "${ovs[@]}" ovs-vsctl --may-exist add-br "${SWITCH_BRIDGE}"
  "${ovs[@]}" ovs-vsctl --may-exist add-port "${SWITCH_BRIDGE}" "${PROV_PORT}" tag="${PROV_VLAN}" \
    -- set interface "${PROV_PORT}" type=internal
  # The OVS pod shares the node's network namespace, so this is the node's address on the provisioning VLAN.
  "${ovs[@]}" ip addr replace "${PROV_GATEWAY_CIDR}" dev "${PROV_PORT}"
  "${ovs[@]}" ip link set "${SWITCH_BRIDGE}" up
  "${ovs[@]}" ip link set "${PROV_PORT}" up
}

main() {
  require_cluster
  load_ovs_module
  install_switch
  configure_bridge
  log "network ready: bridge ${SWITCH_BRIDGE}, ${PROV_PORT} on ${PROV_GATEWAY_CIDR}"
}

main "$@"
