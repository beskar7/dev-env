#!/usr/bin/env bash
# Installs Beskar7 with its Helm chart, advertising the callback on the provisioning address. With BESKAR7_DEV=true
# it builds ${BESKAR7_DIR}, loads the image into kind and installs the local chart. Idempotent.
set -euo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

BESKAR7_CHART_NAME="beskar7"
CALLBACK_CA_VARS='${BESKAR7_NAMESPACE} ${CALLBACK_CA_NAME}'
SERVING_CERT="capb7-serving-cert"

install_callback_ca() {
  log "installing the callback CA ${CALLBACK_CA_NAME} in ${BESKAR7_NAMESPACE}"
  render "${MANIFESTS_DIR}/callback-ca.yaml" "${CALLBACK_CA_VARS}" | kc apply --server-side -f -
  kc -n "${BESKAR7_NAMESPACE}" wait "certificate/${CALLBACK_CA_NAME}" --for=condition=Ready --timeout="${WAIT_TIMEOUT}"
}

build_dev() {
  require_dir "${BESKAR7_DIR}" BESKAR7_DIR
  local image="${BESKAR7_DEV_IMAGE_REPO}:${BESKAR7_DEV_IMAGE_TAG}"
  log "building ${image} from ${BESKAR7_DIR}"
  make -C "${BESKAR7_DIR}" docker-build IMG="${image}"
  load_images "${image}"
}

# install_crds applies the chart's CRDs directly, helm upgrade never touches them.
install_crds() {
  log "applying the Beskar7 CRDs"
  if is_true "${BESKAR7_DEV}"; then
    kc apply --server-side --force-conflicts -f "${BESKAR7_DIR}/charts/${BESKAR7_CHART_NAME}/crds"
    return
  fi
  "${HELM}" show crds "${BESKAR7_CHART_NAME}" --repo "${BESKAR7_CHART_REPO}" --version "${BESKAR7_CHART_VERSION}" |
    kc apply --server-side --force-conflicts -f -
}

install_chart() {
  # Hosts reach the callback on the provisioning address, through the capb7-callback-provisioning Service.
  local args=(
    --kube-context "${DEV_CONTEXT}" --namespace "${BESKAR7_NAMESPACE}" --create-namespace
    --set "bootstrap.urlBase=${BESKAR7_URL_BASE}"
    --set "callback.externalIPs={${BOOT_ADDRESS}}"
    # The boot service relays boot scripts through the in-cluster callback Service.
    --set "callback.externalNames={${BESKAR7_CALLBACK_SERVICE}.${BESKAR7_NAMESPACE}.svc}"
    --set "cleaning.imageURL=${INSPECTOR_URL}"
    # Generic image layouts need Beskar7 to set the Node's providerID, Kairos runs are unaffected.
    --set "nodeProviderID.enabled=true"
    # Lets machines claim hosts of other namespaces through a PhysicalHostPool, see examples/hostpool.
    --set "hostPools.enabled=true"
    # The chart still renders its unused self-signed ClusterIssuer under this name.
    --set "certManager.issuer.name=${CALLBACK_CA_NAME}"
    --set "certManager.issuer.kind=Issuer"
    --wait --timeout "${WAIT_TIMEOUT}"
  )
  if is_true "${BESKAR7_DEV}"; then
    log "installing Beskar7 from ${BESKAR7_DIR} with ${BESKAR7_DEV_IMAGE_REPO}:${BESKAR7_DEV_IMAGE_TAG}"
    "${HELM}" upgrade --install "${BESKAR7_RELEASE}" "${BESKAR7_DIR}/charts/${BESKAR7_CHART_NAME}" "${args[@]}" \
      --set "controllerManager.image.repository=${BESKAR7_DEV_IMAGE_REPO}" \
      --set "controllerManager.image.tag=${BESKAR7_DEV_IMAGE_TAG}"
  else
    log "installing Beskar7 chart ${BESKAR7_CHART_VERSION}"
    "${HELM}" upgrade --install "${BESKAR7_RELEASE}" "${BESKAR7_CHART_NAME}" --repo "${BESKAR7_CHART_REPO}" \
      --version "${BESKAR7_CHART_VERSION}" "${args[@]}"
  fi
  wait_serving_cert
  # TODO: drop the restart for the release once Beskar7's callback server reloads a reissued serving cert; it
  # only reads it at startup. Dev still needs it: the dev tag never changes.
  kc -n "${BESKAR7_NAMESPACE}" rollout restart "deployment/${BESKAR7_DEPLOYMENT}"
  kc -n "${BESKAR7_NAMESPACE}" rollout status "deployment/${BESKAR7_DEPLOYMENT}" --timeout="${WAIT_TIMEOUT}"
}

# wait_serving_cert waits until cert-manager has issued the serving cert for its current spec, e.g. new SANs.
wait_serving_cert() {
  local generation
  generation="$(kc -n "${BESKAR7_NAMESPACE}" get certificate "${SERVING_CERT}" -o jsonpath='{.metadata.generation}')"
  log "waiting for ${SERVING_CERT} generation ${generation}"
  kc -n "${BESKAR7_NAMESPACE}" wait "certificate/${SERVING_CERT}" --timeout="${WAIT_TIMEOUT}" \
    --for=jsonpath="{.status.conditions[?(@.type==\"Ready\")].observedGeneration}=${generation}"
  kc -n "${BESKAR7_NAMESPACE}" wait "certificate/${SERVING_CERT}" --for=condition=Ready --timeout="${WAIT_TIMEOUT}"
}

main() {
  require_cluster
  install_callback_ca
  if is_true "${BESKAR7_DEV}"; then
    build_dev
  fi
  install_crds
  install_chart
  log "Beskar7 ready, callback ${BESKAR7_URL_BASE}"
}

main "$@"
