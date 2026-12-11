FROM quay.io/kairos/kairos-init:v0.7.0 AS kairos-init

FROM ubuntu:24.04
ARG KUBERNETES_VERSION=v1.34.1
RUN apt-get update && apt-get install -y --no-install-recommends \
  curl \
  gpg \
  ca-certificates \
  qemu-guest-agent && apt-get clean && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL "https://pkgs.k8s.io/core:/stable:/${KUBERNETES_VERSION%.*}/deb/Release.key" \
  | gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg \
  && echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/${KUBERNETES_VERSION%.*}/deb/ /" \
  > /etc/apt/sources.list.d/kubernetes.list

# Install required packages
RUN apt-get update && apt-get install -y --no-install-recommends \
    socat \
    conntrack \
    containerd \
    runc \
    kubelet=${KUBERNETES_VERSION#v}-1.1 \
    kubeadm=${KUBERNETES_VERSION#v}-1.1 \
    kubectl=${KUBERNETES_VERSION#v}-1.1 \
  && apt-mark hold kubelet kubeadm kubectl \
  && mkdir -p /etc/containerd && containerd config default > /etc/containerd/config.toml \
  && sed -i '/runc.options/,/}/ s/SystemdCgroup *= *false/SystemdCgroup = true/' /etc/containerd/config.toml \
  && mkdir -p /etc/modules-load.d /etc/sysctl.d \
  && printf 'overlay\nbr_netfilter\n' > /etc/modules-load.d/k8s.conf \
  && printf 'net.bridge.bridge-nf-call-iptables = 1\nnet.bridge.bridge-nf-call-ip6tables = 1\n' > /etc/sysctl.d/99-kubernetes.conf \
  && apt-get clean && rm -rf /var/lib/apt/lists/*

# Downloading kairos kubeadm provider
RUN mkdir -p /system/providers && curl -L https://github.com/kairos-io/provider-kubeadm/releases/download/v4.7.4/agent-provider-kubeadm-v4.7.4-linux-amd64.tar.gz | tar -xz -C /system/providers/ \
  && curl -L https://github.com/kairos-io/provider-kubeadm/archive/refs/tags/v4.7.4.tar.gz | tar -xz -C /tmp \
  && mkdir -p /opt/kubeadm/scripts && cp /tmp/provider-kubeadm-4.7.4/scripts/* /opt/kubeadm/scripts \
  && curl -sL -o /opt/kubeadm/scripts/kube-reconfigure.sh https://raw.githubusercontent.com/clastix/provider-kubeadm/refs/heads/main/scripts/kube-reconfigure.sh \
  && curl -sL -o /opt/kubeadm/scripts/import.sh https://raw.githubusercontent.com/clastix/provider-kubeadm/refs/heads/main/scripts/import.sh \
  && curl -sL -o /opt/kubeadm/scripts/kube-pre-init.sh https://raw.githubusercontent.com/clastix/provider-kubeadm/refs/heads/main/scripts/kube-pre-init.sh \
  && curl -sL -o /opt/kubeadm/scripts/kube-join.sh https://raw.githubusercontent.com/clastix/provider-kubeadm/refs/heads/main/scripts/kube-join.sh

# Pre-pull the images kubeadm needs at join time
ARG IMAGE_PATH=/opt/content/images
ARG COREDNS_VERSION
ARG PROXY_AGENT_VERSION
RUN curl -L https://github.com/google/go-containerregistry/releases/download/v0.21.3/go-containerregistry_Linux_i386.tar.gz | tar -xz -C /tmp \
  && mkdir -p $IMAGE_PATH \
  && mkdir -p /opt/bin \
  && ln -s /usr/bin/ctr /opt/bin/ctr \
  && /tmp/crane pull registry.k8s.io/kas-network-proxy/proxy-agent:${PROXY_AGENT_VERSION} $IMAGE_PATH/40_proxy-agent-${PROXY_AGENT_VERSION}.tar \
  && /tmp/crane pull registry.k8s.io/coredns/coredns:${COREDNS_VERSION} $IMAGE_PATH/30_coredns-${COREDNS_VERSION}.tar \
  && /tmp/crane pull registry.k8s.io/kube-proxy:${KUBERNETES_VERSION} $IMAGE_PATH/10_kube-proxy-${KUBERNETES_VERSION}.tar

ARG MODEL
ARG VERSION=v3.6.0

COPY --from=kairos-init /kairos-init /kairos-init
RUN /kairos-init -l debug -s install -m "${MODEL}" --version "${VERSION}" \
  && /kairos-init -l debug -s init -m "${MODEL}" --version "${VERSION}" \
  && rm -f /kairos-init

# No GRUB menu delay; make ttyS0 the last console so systemd output and a login prompt land on serial
RUN sed -i -e "s|timeout=10|timeout=0|g" /etc/cos/grub.cfg \
  && sed -i -e 's|set kernelcmd="$baseExtraConsole $baseCmd |set kernelcmd="$baseCmd $baseExtraConsole |' /etc/cos/bootargs.cfg \
  && grep -q 'set kernelcmd="$baseCmd $baseExtraConsole ' /etc/cos/bootargs.cfg \
  && systemctl enable serial-getty@ttyS0.service
