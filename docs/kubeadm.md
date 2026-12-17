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

The last line prints the digest you need in step 2:

```
==> uploaded http://172.22.0.1/images/ubuntu-2404-kube-v1.37.1.raw sha256:<hex>
```

## 2. Create the hosts and the cluster

Create the hosts once, they stay when you delete the cluster:

```sh
kubectl --context kind-beskar7-dev create -f examples/kubeadm/hosts.yaml
```

Then the cluster:

```sh
export TARGET_IMAGE_DIGEST=sha256:<hex>
export SSH_PUBLIC_KEY="$(cat ~/.ssh/id_ed25519.pub)"

bin/clusterctl-v1.13.9 generate yaml --from examples/kubeadm/cluster.yaml \
  | kubectl --context kind-beskar7-dev apply -f -
```

[Watch the hosts come up](capi.md#watch-the-hosts-come-up). The workers start once the control plane is initialized.

Values in the template worth knowing:

| Value | Why |
|---|---|
| `172.22.0.10` | A free address on the provisioning network, outside the DHCP range `172.22.0.100` to `172.22.0.199`. kube-vip claims it for the Kubernetes API. |
| `enp1s0` | The hosts' NIC as Ubuntu names it. kube-vip announces the address on it. |

## 3. Install a pod network

Do this once the control plane is initialized. Its Node stays `NotReady` until a pod network is installed.

Copy the kubeconfig into the kind node as in [Access the cluster](capi.md#access-the-cluster), then:

```sh
docker exec beskar7-dev-control-plane kubectl --kubeconfig /root/kubeadm.kubeconfig apply \
  -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml
```

Flannel's default pod network, `10.244.0.0/16`, is also the template's. To use another one, change it in both.

The control plane turns `Ready` shortly after Flannel starts. The workers join as their hosts finish provisioning.

## Troubleshooting

| Symptom | Check |
|---|---|
| The control plane boots but never initializes | The NIC name. Read the boot messages on the VNC console and compare it with `vip_interface` in the template. |
| Nodes stay `NotReady` | The Flannel pods in the `kube-flannel` namespace. |

For anything else, see [Cluster API in the dev env](capi.md#troubleshooting).
