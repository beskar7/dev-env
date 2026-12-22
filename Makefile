# Beskar7 dev environment: a kind cluster with Cluster API, Beskar7 and fake bare metal hosts on an Open vSwitch L2 network.
GO ?= go
DOCKER ?= docker
KUBECTL ?= kubectl

# Tools are installed per repo so every contributor runs the same versions.
LOCALBIN ?= $(CURDIR)/bin
KIND_VERSION ?= v0.33.0
HELM_VERSION ?= v4.2.2
# Matches sigs.k8s.io/cluster-api in Beskar7's go.mod.
CLUSTERCTL_VERSION ?= v1.13.9
YQ_VERSION ?= v4.55.1

# Downloaded binaries carry their version in the name, so bumping a version downloads it again.
GOOS ?= $(shell $(GO) env GOOS)
GOARCH ?= $(shell $(GO) env GOARCH)
KIND ?= $(LOCALBIN)/kind-$(KIND_VERSION)
HELM ?= $(LOCALBIN)/helm-$(HELM_VERSION)
CLUSTERCTL ?= $(LOCALBIN)/clusterctl-$(CLUSTERCTL_VERSION)
YQ ?= $(LOCALBIN)/yq-$(YQ_VERSION)

DEV_CLUSTER_NAME ?= beskar7-dev
DEV_CONTEXT ?= kind-$(DEV_CLUSTER_NAME)

# true builds and installs the sibling checkouts instead of the releases.
BESKAR7_DEV ?= false
INSPECTOR_DEV ?= false
FORGE_DEV ?= false
# The checkouts live in GOPATH, its first entry when it lists several.
GOPATH_DIR ?= $(firstword $(subst :, ,$(shell $(GO) env GOPATH)))
BESKAR7_SRC_DIR ?= $(GOPATH_DIR)/src/github.com/beskar7
BESKAR7_DIR ?= $(BESKAR7_SRC_DIR)/beskar7
INSPECTOR_DIR ?= $(BESKAR7_SRC_DIR)/beskar7-inspector
FORGE_DIR ?= $(BESKAR7_SRC_DIR)/forge

SCRIPTS_DIR ?= scripts
KAIROS_DIR ?= images/kairos
# Boot test: the image to upload and boot.
FILE ?= $(CURDIR)/$(KAIROS_DIR)/out/kairos.raw
KAIROS_IMAGE_NAME = kairos.raw
NAME ?= $(KAIROS_IMAGE_NAME)
# Kairos, or Generic for cloud-init images.
LAYOUT ?= Kairos
SCRIPT_ENV = KIND=$(KIND) HELM=$(HELM) CLUSTERCTL=$(CLUSTERCTL) YQ=$(YQ) KUBECTL=$(KUBECTL) DOCKER=$(DOCKER) \
	DEV_CLUSTER_NAME=$(DEV_CLUSTER_NAME) DEV_CONTEXT=$(DEV_CONTEXT) \
	BESKAR7_DEV=$(BESKAR7_DEV) BESKAR7_DIR=$(BESKAR7_DIR) INSPECTOR_DEV=$(INSPECTOR_DEV) INSPECTOR_DIR=$(INSPECTOR_DIR) \
	FORGE_DEV=$(FORGE_DEV) FORGE_DIR=$(FORGE_DIR) \
	IMAGE_FILE=$(FILE) IMAGE_NAME=$(NAME) IMAGE_LAYOUT=$(LAYOUT)

.DEFAULT_GOAL := help

.PHONY: help
help: ## Show this help
	@awk 'BEGIN {FS = ":.*##"; printf "Usage: make <target>\n\n"} /^[a-zA-Z_0-9-]+:.*?##/ { printf "  %-16s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

.PHONY: dev
dev: ## Bring everything up, idempotent (BESKAR7_DEV=true, INSPECTOR_DEV=true use your checkouts)
	$(MAKE) cluster capi beskar7-install network kubevirt boot

.PHONY: beskar7
beskar7: ## Rebuild your Beskar7 checkout and reinstall it
	$(MAKE) beskar7-install BESKAR7_DEV=true

.PHONY: inspector
inspector: ## Rebuild your inspector checkout and serve it
	$(MAKE) boot INSPECTOR_DEV=true

.PHONY: image
image: ## Build the Kairos disk and upload it, or upload FILE=path as NAME=name
ifeq ($(origin FILE),file)
# Without FILE this builds the Kairos disk, which must not be stored under another image's name.
	$(if $(filter-out $(KAIROS_IMAGE_NAME),$(NAME)),$(error NAME=$(NAME) needs FILE=path/to/image, without FILE make image builds $(KAIROS_IMAGE_NAME)))
	bash $(KAIROS_DIR)/build.sh
endif
	$(SCRIPT_ENV) bash $(SCRIPTS_DIR)/upload-image.sh

.PHONY: machine
machine: $(YQ) ## Boot the host of examples/machine into the uploaded image NAME (kairos.raw), LAYOUT=Generic for cloud-init images
	$(SCRIPT_ENV) bash $(SCRIPTS_DIR)/machine.sh create

.PHONY: machine-delete
machine-delete: ## Delete the machine, releasing its host
	$(SCRIPT_ENV) bash $(SCRIPTS_DIR)/machine.sh delete

.PHONY: kubeadm
kubeadm: $(YQ) ## Create the cluster of examples/kubeadm, its image uploaded with make image
	$(SCRIPT_ENV) bash $(SCRIPTS_DIR)/cluster.sh kubeadm

.PHONY: forge
forge: $(KIND) $(HELM) ## Install Forge, the web console (FORGE_DEV=true builds your checkout)
	$(SCRIPT_ENV) bash $(SCRIPTS_DIR)/forge.sh

.PHONY: down
down: $(KIND) ## Delete the kind cluster
	$(KIND) delete cluster --name $(DEV_CLUSTER_NAME)

# The steps of make dev, each idempotent and runnable on its own.

.PHONY: cluster capi beskar7-install network kubevirt boot
cluster: $(KIND)
	@$(KIND) get clusters | grep -qx $(DEV_CLUSTER_NAME) || $(KIND) create cluster --name $(DEV_CLUSTER_NAME)

capi: $(CLUSTERCTL)
	$(SCRIPT_ENV) bash $(SCRIPTS_DIR)/capi.sh

beskar7-install: $(KIND) $(HELM)
	$(SCRIPT_ENV) bash $(SCRIPTS_DIR)/beskar7.sh

network: $(KIND)
	$(SCRIPT_ENV) bash $(SCRIPTS_DIR)/network.sh

kubevirt: $(HELM)
	$(SCRIPT_ENV) bash $(SCRIPTS_DIR)/kubevirt.sh

boot: $(KIND)
	$(SCRIPT_ENV) bash $(SCRIPTS_DIR)/boot.sh


.PHONY: test
test: ## Run the boot service tests
	cd boot && $(GO) test ./...


$(LOCALBIN):
	mkdir -p $(LOCALBIN)

$(KIND): | $(LOCALBIN)
	curl -fsSL -o $@ https://github.com/kubernetes-sigs/kind/releases/download/$(KIND_VERSION)/kind-$(GOOS)-$(GOARCH)
	chmod +x $@

$(HELM): | $(LOCALBIN)
	curl -fsSL https://get.helm.sh/helm-$(HELM_VERSION)-$(GOOS)-$(GOARCH).tar.gz | tar -xzO $(GOOS)-$(GOARCH)/helm > $@
	chmod +x $@

$(CLUSTERCTL): | $(LOCALBIN)
	curl -fsSL -o $@ https://github.com/kubernetes-sigs/cluster-api/releases/download/$(CLUSTERCTL_VERSION)/clusterctl-$(GOOS)-$(GOARCH)
	chmod +x $@

$(YQ): | $(LOCALBIN)
	curl -fsSL -o $@ https://github.com/mikefarah/yq/releases/download/$(YQ_VERSION)/yq_$(GOOS)_$(GOARCH)
	chmod +x $@
