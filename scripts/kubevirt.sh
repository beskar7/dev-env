#!/usr/bin/env bash
# Installs KubeVirt and KubeVirtBMC on the kind dev cluster: the VMs and Redfish BMCs of the fake hosts. Idempotent.
# KubeVirt is trimmed to its core in manifests/kubevirt.yaml: no CDI, no export proxy, no templates.
set -euo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

KUBEVIRT_NAMESPACE="kubevirt"
KUBEVIRT_RELEASE_URL="https://github.com/kubevirt/kubevirt/releases/download/${KUBEVIRT_VERSION}"
KUBEVIRT_VARS='${KUBEVIRT_NAMESPACE} ${KUBEVIRT_USE_EMULATION}'
OPERATOR_REPLICAS=1

install_kubevirt() {
  log "installing KubeVirt ${KUBEVIRT_VERSION}"
  # Forced, so a rerun takes back the replicas the scale below changed.
  kc apply --server-side --force-conflicts -f "${KUBEVIRT_RELEASE_URL}/kubevirt-operator.yaml"
  # The KubeVirt CR does not size the operator itself.
  kc -n "${KUBEVIRT_NAMESPACE}" scale deployment/virt-operator --replicas="${OPERATOR_REPLICAS}"

  export KUBEVIRT_NAMESPACE KUBEVIRT_USE_EMULATION=false
  if ! node_exec test -e /dev/kvm; then
    log "no /dev/kvm in ${KIND_NODE}, enabling software emulation"
    KUBEVIRT_USE_EMULATION=true
  fi
  render "${MANIFESTS_DIR}/kubevirt.yaml" "${KUBEVIRT_VARS}" | kc apply --server-side --force-conflicts -f -

  kc -n "${KUBEVIRT_NAMESPACE}" wait kubevirt/kubevirt --for=jsonpath='{.status.phase}'=Deployed --timeout="${WAIT_TIMEOUT}"
  # VMs cannot be created until virt-api serves its webhooks again.
  kc -n "${KUBEVIRT_NAMESPACE}" rollout status deployment/virt-api --timeout="${WAIT_TIMEOUT}"
}

install_kubevirtbmc() {
  log "installing KubeVirtBMC chart ${KUBEVIRTBMC_CHART_VERSION}"
  "${HELM}" upgrade --install kubevirtbmc kubevirtbmc --repo "${KUBEVIRTBMC_REPO}" \
    --version "${KUBEVIRTBMC_CHART_VERSION}" --kube-context "${DEV_CONTEXT}" \
    --namespace "${KUBEVIRTBMC_NAMESPACE}" --create-namespace --wait --timeout "${WAIT_TIMEOUT}"
}

main() {
  require_cluster
  install_kubevirt
  install_kubevirtbmc
  log "KubeVirt and KubeVirtBMC ready"
}

main "$@"
