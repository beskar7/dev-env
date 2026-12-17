# Create a kubeadm cluster

Creates the cluster `kubeadm` from [`examples/kubeadm`](../examples/kubeadm): Kubernetes
v1.37.1 on Ubuntu 24.04.

Read [Cluster API in the dev env](capi.md) first and run `make dev`. Run every command from the root of this repo.

## 1. Upload the image

You need a raw GPT disk image with kubeadm, the kubelet, containerd and cloud-init with the `NoCloud` datasource.
[capi-nocloud-images](https://github.com/patrostkowski/capi-nocloud-images) builds one with
`make build OS=ubuntu-2404 VERSION=v1.37 FORMAT=raw`.

```sh
make image FILE=/path/to/ubuntu-2404-kube-v1.37.1.raw NAME=ubuntu-2404-kube-v1.37.1.raw
```

Keep the `NAME`, the cluster template boots that image.

## 2. Create the hosts and the cluster

```sh
make kubeadm
```

This creates the hosts if they do not exist yet, the pod network, then the cluster. It reads the image's digest from
the boot service and your SSH key from `~/.ssh/id_ed25519.pub`. For another key, set `SSH_PUBLIC_KEY`.

[Watch the hosts come up](capi.md#watch-the-hosts-come-up). The workers start once the control plane is initialized.

Values in the template worth knowing:

| Value | Why |
|---|---|
| `172.22.0.10` | A free address on the provisioning network, outside the DHCP range `172.22.0.100` to `172.22.0.199`. kube-vip claims it for the Kubernetes API. |
| `enp1s0` | The hosts' NIC as Ubuntu names it. kube-vip announces the address on it. |

## Pod network

Cluster API installs Flannel on its own once the control plane's API server answers. `examples/kubeadm/flannel.yaml`
holds Flannel's manifest in a ConfigMap and a `ClusterResourceSet` that applies it to every `Cluster` in the namespace
labelled `cni: flannel`.

The control plane turns `Ready` shortly after Flannel starts. The workers join as their hosts finish provisioning.

- **Another pod CIDR**: change `10.244.0.0/16` in both `flannel.yaml` and `cluster.yaml`.
- **Another pod network**: replace the manifest in the ConfigMap. Any YAML works.

It is applied once. A later change to `flannel.yaml` only reaches new clusters.

## Troubleshooting

| Symptom | Check |
|---|---|
| The control plane boots but never initializes | The NIC name. Read the boot messages on the VNC console and compare it with `vip_interface` in the template. |
| Nodes stay `NotReady` | That Flannel was applied: `kubectl -n kubeadm describe clusterresourceset,clusterresourcesetbinding`. Then the pods in the new cluster's `kube-flannel` namespace. |

For anything else, see [Cluster API in the dev env](capi.md#troubleshooting).
