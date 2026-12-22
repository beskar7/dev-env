#!/usr/bin/env bash
# Installs Forge, the Beskar7 web console, with a local admin account and a TLS proxy. With FORGE_DEV=true it builds
# ${FORGE_DIR}, loads the images into kind and installs the local chart. Idempotent.
set -euo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

FORGE_VARS='${FORGE_NAMESPACE} ${FORGE_ADMIN_GROUP} ${FORGE_LOCAL_PORT} ${FORGE_PROXY_IMAGE}'
FORGE_ACCOUNTS_VARS='${FORGE_NAMESPACE} ${FORGE_ACCOUNTS_SECRET} ${FORGE_ADMIN_USER} ${FORGE_ADMIN_GROUP} ${FORGE_PASSWORD_HASH}'
FORGE_VALUES_VARS='${FORGE_LOCAL_PORT} ${FORGE_ACCOUNTS_SECRET} ${DEV_CLUSTER_NAME} ${BESKAR7_NAMESPACE}'
FORGE_IMAGE_TAG="${FORGE_CHART_VERSION}"
if is_true "${FORGE_DEV}"; then
  FORGE_IMAGE_TAG="${FORGE_DEV_IMAGE_TAG}"
fi
GATEWAY_IMAGE="${FORGE_IMAGE_REGISTRY}/forge-gateway:${FORGE_IMAGE_TAG}"
FRONTEND_IMAGE="${FORGE_IMAGE_REGISTRY}/forge-frontend:${FORGE_IMAGE_TAG}"

build_dev() {
  require_dir "${FORGE_DIR}" FORGE_DIR
  log "building ${GATEWAY_IMAGE} and ${FRONTEND_IMAGE} from ${FORGE_DIR}"
  "${DOCKER}" build -t "${GATEWAY_IMAGE}" --build-arg VERSION="${FORGE_IMAGE_TAG}" "${FORGE_DIR}/gateway"
  "${DOCKER}" build -t "${FRONTEND_IMAGE}" "${FORGE_DIR}/frontend"
  load_images "${GATEWAY_IMAGE}" "${FRONTEND_IMAGE}"
}

# create_accounts leaves an existing Secret alone, it may hold accounts added in Forge.
create_accounts() {
  if kc -n "${FORGE_NAMESPACE}" get secret "${FORGE_ACCOUNTS_SECRET}" >/dev/null 2>&1; then
    log "keeping the accounts in ${FORGE_NAMESPACE}/${FORGE_ACCOUNTS_SECRET}"
    return
  fi
  log "creating the Forge account ${FORGE_ADMIN_USER}"
  FORGE_PASSWORD_HASH="$("${DOCKER}" run --rm -i --network none "${GATEWAY_IMAGE}" hash-password \
    <<<"${FORGE_ADMIN_PASSWORD}")"
  export FORGE_PASSWORD_HASH
  render "${MANIFESTS_DIR}/forge-accounts.yaml" "${FORGE_ACCOUNTS_VARS}" | kc create -f -
}

install_chart() {
  local chart=("${FORGE_CHART}" --version "${FORGE_CHART_VERSION}")
  if is_true "${FORGE_DEV}"; then
    chart=("${FORGE_DIR}/charts/forge")
  fi
  log "installing Forge ${FORGE_IMAGE_TAG} from ${chart[0]}"
  render "${MANIFESTS_DIR}/forge-values.yaml" "${FORGE_VALUES_VARS}" |
    "${HELM}" upgrade --install "${FORGE_RELEASE}" "${chart[@]}" \
      --kube-context "${DEV_CONTEXT}" --namespace "${FORGE_NAMESPACE}" --values - \
      --set "global.imageRegistry=${FORGE_IMAGE_REGISTRY}" \
      --set "gateway.image.tag=${FORGE_IMAGE_TAG}" --set "frontend.image.tag=${FORGE_IMAGE_TAG}" \
      --wait --timeout "${WAIT_TIMEOUT}"
  if is_true "${FORGE_DEV}"; then
    # The dev tag never changes, so helm alone would keep the old pods.
    kc -n "${FORGE_NAMESPACE}" rollout restart deployment/forge-gateway deployment/forge-frontend
    kc -n "${FORGE_NAMESPACE}" rollout status deployment/forge-gateway --timeout="${WAIT_TIMEOUT}"
    kc -n "${FORGE_NAMESPACE}" rollout status deployment/forge-frontend --timeout="${WAIT_TIMEOUT}"
  fi
}

main() {
  require_cluster
  kc get namespace "${BESKAR7_NAMESPACE}" >/dev/null 2>&1 || die "Beskar7 is not installed, run 'make dev' first"
  if is_true "${FORGE_DEV}"; then
    build_dev
  fi
  render "${MANIFESTS_DIR}/forge.yaml" "${FORGE_VARS}" | kc apply --server-side --force-conflicts -f -
  create_accounts
  install_chart
  kc -n "${FORGE_NAMESPACE}" rollout status deployment/tls-proxy --timeout="${WAIT_TIMEOUT}"
  log "Forge ready, open it with:"
  printf '    %s --context %s -n %s port-forward svc/tls-proxy %s\n' \
    "${KUBECTL}" "${DEV_CONTEXT}" "${FORGE_NAMESPACE}" "${FORGE_LOCAL_PORT}"
  printf '    https://localhost:%s, first login %s / %s\n' \
    "${FORGE_LOCAL_PORT}" "${FORGE_ADMIN_USER}" "${FORGE_ADMIN_PASSWORD}"
}

main "$@"
