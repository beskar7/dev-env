#!/usr/bin/env bash
# Shared settings for the dev-env scripts. Every value can be overridden from the environment.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
MANIFESTS_DIR="${ROOT_DIR}/manifests"
IMAGES_DIR="${ROOT_DIR}/images"
BOOT_SOURCE_DIR="${ROOT_DIR}/boot"

# Exported so envsubst can render the manifests.
set -a

# Tools, the Makefile passes the pinned ones from bin/.
KIND="${KIND:-kind}"
HELM="${HELM:-helm}"
CLUSTERCTL="${CLUSTERCTL:-clusterctl}"
YQ="${YQ:-yq}"
KUBECTL="${KUBECTL:-kubectl}"
DOCKER="${DOCKER:-docker}"
WAIT_TIMEOUT="${WAIT_TIMEOUT:-10m}"

# Dev cluster.
DEV_CLUSTER_NAME="${DEV_CLUSTER_NAME:-beskar7-dev}"
DEV_CONTEXT="${DEV_CONTEXT:-kind-${DEV_CLUSTER_NAME}}"
KIND_NODE="${KIND_NODE:-${DEV_CLUSTER_NAME}-control-plane}"

# Cluster API, installed with clusterctl. Matches sigs.k8s.io/cluster-api in Beskar7's go.mod.
CAPI_VERSION="${CAPI_VERSION:-v1.13.9}"

# Beskar7. BESKAR7_DEV=true builds ${BESKAR7_DIR} and installs its local chart instead of the release.
BESKAR7_DEV="${BESKAR7_DEV:-false}"
# The checkouts live in GOPATH, its first entry when it lists several.
GOPATH_DIR="${GOPATH_DIR:-$(go env GOPATH | cut -d: -f1)}"
BESKAR7_SRC_DIR="${BESKAR7_SRC_DIR:-${GOPATH_DIR}/src/github.com/beskar7}"
BESKAR7_DIR="${BESKAR7_DIR:-${BESKAR7_SRC_DIR}/beskar7}"
BESKAR7_CHART_VERSION="${BESKAR7_CHART_VERSION:-0.16.1}"
BESKAR7_CHART_REPO="${BESKAR7_CHART_REPO:-https://beskar7.github.io/beskar7}"
BESKAR7_RELEASE="${BESKAR7_RELEASE:-beskar7}"
BESKAR7_NAMESPACE="${BESKAR7_NAMESPACE:-capb7-system}"
BESKAR7_DEPLOYMENT="${BESKAR7_DEPLOYMENT:-capb7-controller-manager}"
# The chart's callback Service, which the boot service calls in cluster.
BESKAR7_CALLBACK_SERVICE="${BESKAR7_CALLBACK_SERVICE:-capb7-controller-manager}"
BESKAR7_DEV_IMAGE_REPO="${BESKAR7_DEV_IMAGE_REPO:-ghcr.io/beskar7/manager}"
BESKAR7_DEV_IMAGE_TAG="${BESKAR7_DEV_IMAGE_TAG:-dev}"
BESKAR7_CALLBACK_PORT="${BESKAR7_CALLBACK_PORT:-8082}"
CALLBACK_CA_NAME="${CALLBACK_CA_NAME:-dev-callback-ca}"

# Inspector. INSPECTOR_DEV=true builds ${INSPECTOR_DIR} and serves it instead of the release.
INSPECTOR_DEV="${INSPECTOR_DEV:-false}"
INSPECTOR_DIR="${INSPECTOR_DIR:-${BESKAR7_SRC_DIR}/beskar7-inspector}"
# Inspector v0.8.0 speaks contract v5, the one Beskar7 v0.16.1 speaks.
INSPECTOR_RELEASE_IMAGE="${INSPECTOR_RELEASE_IMAGE:-ghcr.io/beskar7/beskar7-inspector:v0.8.0@sha256:9d9a25e7a2aa78a541ff6a95b3eb551da62df4bd3f6cb14d86e58f1f28ac4c5a}"
INSPECTOR_DEV_IMAGE="${INSPECTOR_DEV_IMAGE:-beskar7-dev/beskar7-inspector:dev}"

# Forge, the web console. FORGE_DEV=true builds ${FORGE_DIR} and installs its local chart instead of the release.
FORGE_DEV="${FORGE_DEV:-false}"
FORGE_DIR="${FORGE_DIR:-${BESKAR7_SRC_DIR}/forge}"
FORGE_CHART="${FORGE_CHART:-oci://ghcr.io/beskar7/charts/forge}"
FORGE_CHART_VERSION="${FORGE_CHART_VERSION:-0.1.0}"
FORGE_IMAGE_REGISTRY="${FORGE_IMAGE_REGISTRY:-ghcr.io/beskar7}"
FORGE_DEV_IMAGE_TAG="${FORGE_DEV_IMAGE_TAG:-dev}"
FORGE_RELEASE="forge"
FORGE_NAMESPACE="${FORGE_NAMESPACE:-forge}"
FORGE_ACCOUNTS_SECRET="${FORGE_ACCOUNTS_SECRET:-forge-local-accounts}"
FORGE_ADMIN_USER="${FORGE_ADMIN_USER:-admin}"
FORGE_ADMIN_GROUP="${FORGE_ADMIN_GROUP:-forge-admins}"
# At least 12 characters, Forge refuses shorter ones.
FORGE_ADMIN_PASSWORD="${FORGE_ADMIN_PASSWORD:-forge-dev-password}"
FORGE_PROXY_IMAGE="${FORGE_PROXY_IMAGE:-caddy:2.11.7}"
# Local end of the port-forward and part of Forge's public URL.
FORGE_LOCAL_PORT="${FORGE_LOCAL_PORT:-8443}"

# Fake bare metal versions.
KUBEVIRT_VERSION="${KUBEVIRT_VERSION:-v1.9.0}"
# Chart 0.8.0 ships KubeVirtBMC v0.11.0.
KUBEVIRTBMC_CHART_VERSION="${KUBEVIRTBMC_CHART_VERSION:-0.8.0}"
KUBEVIRTBMC_REPO="${KUBEVIRTBMC_REPO:-https://charts.kubevirtbmc.io/}"
KUBEVIRTBMC_NAMESPACE="${KUBEVIRTBMC_NAMESPACE:-kubevirtbmc-system}"
OVS_CNI_VERSION="${OVS_CNI_VERSION:-v0.39.0}"
MULTUS_VERSION="${MULTUS_VERSION:-v4.2.2}"
OVS_IMAGE="${OVS_IMAGE:-beskar7-dev/openvswitch:dev}"

# Fake switch.
SWITCH_NAMESPACE="${SWITCH_NAMESPACE:-dev-env-net}"
SWITCH_BRIDGE="${SWITCH_BRIDGE:-dev-switch}"
PROV_PORT="${PROV_PORT:-prov0}"
PROV_VLAN="${PROV_VLAN:-100}"
PROV_GATEWAY_CIDR="${PROV_GATEWAY_CIDR:-172.22.0.1/24}"

# Boot services on the provisioning VLAN: dnsmasq (DHCP, TFTP) and the boot service, reached on the kind node's
# provisioning address.
BOOT_NAMESPACE="${BOOT_NAMESPACE:-dev-env-boot}"
BOOT_ADDRESS="${BOOT_ADDRESS:-${PROV_GATEWAY_CIDR%/*}}"
DHCP_RANGE_START="${DHCP_RANGE_START:-172.22.0.100}"
DHCP_RANGE_END="${DHCP_RANGE_END:-172.22.0.199}"
DNSMASQ_IMAGE="${DNSMASQ_IMAGE:-beskar7-dev/dnsmasq:dev}"
BOOT_SERVICE_IMAGE="${BOOT_SERVICE_IMAGE:-beskar7-dev/boot-service:dev}"
BOOT_IMAGES_SIZE="${BOOT_IMAGES_SIZE:-50Gi}"
# Local end of the boot service port-forward, for uploads and digest lookups.
BOOT_LOCAL_PORT="${BOOT_LOCAL_PORT:-18080}"
# Defaults for make image and make machine: the image images/kairos builds.
IMAGE_FILE="${IMAGE_FILE:-${ROOT_DIR}/images/kairos/out/kairos.raw}"
IMAGE_NAME="${IMAGE_NAME:-kairos.raw}"
# How the inspector places the per-host data: Kairos (COS_OEM) or Generic (cloud-init NoCloud config drive).
IMAGE_LAYOUT="${IMAGE_LAYOUT:-Kairos}"

# Derived: what hosts reach on the provisioning network.
BESKAR7_URL_BASE="https://${BOOT_ADDRESS}:${BESKAR7_CALLBACK_PORT}"
INSPECTOR_URL="http://${BOOT_ADDRESS}/inspector"

set +a

kc() {
  "${KUBECTL}" --context "${DEV_CONTEXT}" "$@"
}

log() {
  printf '==> %s\n' "$*"
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

is_true() {
  [[ "$1" == "true" ]]
}

# render FILE VARS substitutes only the listed ${VARS} in a manifest template.
render() {
  envsubst "$2" <"$1"
}

require_cluster() {
  kc get --raw /readyz >/dev/null 2>&1 || die "context ${DEV_CONTEXT} is not reachable, run 'make dev' first"
  "${DOCKER}" inspect "${KIND_NODE}" >/dev/null 2>&1 || die "kind node container ${KIND_NODE} not found"
}

require_dir() {
  [[ -d "$1" ]] || die "$1 not found, set $2"
}

node_exec() {
  "${DOCKER}" exec "${KIND_NODE}" "$@"
}

# load_images IMAGE... loads locally built images into the kind node.
load_images() {
  "${KIND}" load docker-image "$@" --name "${DEV_CLUSTER_NAME}"
}

boot_port_open() {
  (exec 3<>"/dev/tcp/127.0.0.1/${BOOT_LOCAL_PORT}") 2>/dev/null
}

# forward_boot_service port-forwards the boot service to BOOT_LOCAL_PORT until the script exits: the host cannot
# reach the provisioning address.
forward_boot_service() {
  local service="svc/boot-service" port=80 timeout_seconds=30
  boot_port_open && die "localhost:${BOOT_LOCAL_PORT} is already in use, set BOOT_LOCAL_PORT"
  # Not through kc: a backgrounded function is a subshell, and killing it would leave kubectl running.
  "${KUBECTL}" --context "${DEV_CONTEXT}" -n "${BOOT_NAMESPACE}" port-forward "${service}" \
    "${BOOT_LOCAL_PORT}:${port}" >/dev/null 2>&1 &
  BOOT_FORWARD_PID=$!
  trap 'kill "${BOOT_FORWARD_PID}" 2>/dev/null || true' EXIT
  local i
  for ((i = 0; i < timeout_seconds; i++)); do
    boot_port_open && return
    kill -0 "${BOOT_FORWARD_PID}" 2>/dev/null || die "port-forward to ${service} exited"
    sleep 1
  done
  die "port-forward to ${service} did not become ready"
}

# image_digest NAME prints the digest the boot service stored for an uploaded image, from its sha256sum format file.
image_digest() {
  local sum
  sum="$(curl -fsS "$(boot_service_url "images/$1.sha256")")" ||
    die "no $1 on the boot service, upload it with 'make image' first"
  printf 'sha256:%s' "${sum%% *}"
}

# create_hosts DIR NAMESPACE VM creates DIR/hosts.yaml unless VM exists: after that the BMCs own the VMs' runStrategy,
# the hosts' power.
create_hosts() {
  if kc -n "$2" get virtualmachine "$3" >/dev/null 2>&1; then
    return
  fi
  log "creating the hosts of $2"
  kc create -f "$1/hosts.yaml"
}

# boot_service_url PATH is the forwarded boot service URL of PATH.
boot_service_url() {
  printf 'http://127.0.0.1:%s/%s' "${BOOT_LOCAL_PORT}" "$1"
}
