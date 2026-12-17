#!/usr/bin/env bash
# Installs Cluster API core, the kubeadm and the Kairos (k0s, k3s) providers with clusterctl, which brings cert-manager
# too. Idempotent.
set -euo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

CAPI_NAMESPACE="capi-system"
CAPI_DEPLOYMENT="capi-controller-manager"
# Declares the Kairos providers and pins their version.
CLUSTERCTL_CONFIG="${ROOT_DIR}/.cluster-api/clusterctl.yaml"
KAIROS_PROVIDER="kairos-io"
KAIROS_BOOTSTRAP_NAMESPACE="capi-kairos-bootstrap-system"
KAIROS_BOOTSTRAP_DEPLOYMENT="capi-kairos-bootstrap-controller-manager"
MANAGEMENT_API_PORT=6443

deployment_exists() {
  kc -n "$1" get deployment "$2" >/dev/null 2>&1
}

# init_providers runs clusterctl init for the given providers.
init_providers() {
  # ClusterClass and topology Clusters.
  CLUSTER_TOPOLOGY=true "${CLUSTERCTL}" init --config "${CLUSTERCTL_CONFIG}" --kubeconfig-context "${DEV_CONTEXT}" \
    "$@" --wait-providers --wait-provider-timeout "$((10 * 60))"
}

install_providers() {
  if ! deployment_exists "${CAPI_NAMESPACE}" "${CAPI_DEPLOYMENT}"; then
    log "installing Cluster API ${CAPI_VERSION} with the kubeadm and Kairos providers"
    init_providers --core "cluster-api:${CAPI_VERSION}" \
      --bootstrap "kubeadm:${CAPI_VERSION},${KAIROS_PROVIDER}" \
      --control-plane "kubeadm:${CAPI_VERSION},${KAIROS_PROVIDER}"
    return
  fi
  log "Cluster API already installed, skipping (run 'make down' to start over)"
  # A cluster from before the Kairos providers were added.
  if ! deployment_exists "${KAIROS_BOOTSTRAP_NAMESPACE}" "${KAIROS_BOOTSTRAP_DEPLOYMENT}"; then
    log "adding the missing Kairos providers"
    init_providers --bootstrap "${KAIROS_PROVIDER}" --control-plane "${KAIROS_PROVIDER}"
  fi
}

# node_address is the kind node's own address: hosts route to it, and the API server's cert covers it, not BOOT_ADDRESS.
node_address() {
  kc get node "${KIND_NODE}" -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}' | cut -d' ' -f1
}

# configure_kairos gives k0s and k3s nodes an address to push their kubeconfig to, the default is in-cluster only.
configure_kairos() {
  local address
  address="$(node_address)"
  [[ -n "${address}" ]] || die "node ${KIND_NODE} has no InternalIP"
  kc -n "${KAIROS_BOOTSTRAP_NAMESPACE}" set env "deployment/${KAIROS_BOOTSTRAP_DEPLOYMENT}" \
    "KAIROS_MANAGEMENT_API_OVERRIDE=https://${address}:${MANAGEMENT_API_PORT}"
  kc -n "${KAIROS_BOOTSTRAP_NAMESPACE}" rollout status "deployment/${KAIROS_BOOTSTRAP_DEPLOYMENT}" \
    --timeout "${WAIT_TIMEOUT}"
}

main() {
  require_cluster
  install_providers
  configure_kairos
  log "Cluster API ready"
}

main "$@"
