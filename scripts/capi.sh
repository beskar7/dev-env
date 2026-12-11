#!/usr/bin/env bash
# Installs Cluster API core and the kubeadm providers with clusterctl, which brings cert-manager too. Idempotent.
set -euo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

CAPI_NAMESPACE="capi-system"
CAPI_DEPLOYMENT="capi-controller-manager"

main() {
  require_cluster
  if kc -n "${CAPI_NAMESPACE}" get deployment "${CAPI_DEPLOYMENT}" >/dev/null 2>&1; then
    log "Cluster API already installed, skipping (run 'make down' to start over)"
    return
  fi
  log "installing Cluster API ${CAPI_VERSION} with the kubeadm providers"
  # ClusterClass and topology Clusters.
  CLUSTER_TOPOLOGY=true "${CLUSTERCTL}" init --kubeconfig-context "${DEV_CONTEXT}" \
    --core "cluster-api:${CAPI_VERSION}" \
    --bootstrap "kubeadm:${CAPI_VERSION}" \
    --control-plane "kubeadm:${CAPI_VERSION}" \
    --wait-providers --wait-provider-timeout "$((10 * 60))"
  log "Cluster API ready"
}

main "$@"
