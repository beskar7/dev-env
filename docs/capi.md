# Create a kubeadm cluster with Cluster API

Turns the three fake hosts into a Kubernetes cluster: one control plane on `fake-0`, workers on `fake-1` and `fake-2`.
It uses Beskar7's default cluster template, `templates/cluster-template.yaml`, with an Ubuntu 24.04 image.

Run every command from the root of this repo.

## Before you start

- `make dev` has finished and the hosts are `Available`:

  ```sh
  kubectl config use-context kind-beskar7-dev
  kubectl -n dev-env-hosts get physicalhosts
  ```

- No host is in use by `make machine`. If one is, run `make machine-delete` for it.
- A Beskar7 checkout in `../beskar7` that has `templates/cluster-template.yaml`.
- A raw GPT disk image with kubeadm, the kubelet, containerd and cloud-init with the `NoCloud` datasource.
  [capi-nocloud-images](https://github.com/patrostkowski/capi-nocloud-images) builds one with
  `make build OS=ubuntu-2404 VERSION=v1.37 FORMAT=raw`.

## 1. Upload the image

```sh
make image FILE=/path/to/ubuntu-2404-kube-v1.37.1.raw NAME=ubuntu-2404-kube-v1.37.1.raw
```

The last line prints the URL and digest you need in step 3:

```
==> uploaded http://172.22.0.1/images/ubuntu-2404-kube-v1.37.1.raw sha256:<hex>
```

## 2. Label the hosts

The template picks hosts by their `node-role` label, which `make dev` does not set.

```sh
kubectl -n dev-env-hosts label physicalhost fake-0 node-role=control-plane
kubectl -n dev-env-hosts label physicalhost fake-1 fake-2 node-role=worker
```

## 3. Generate and apply the cluster

Replace `<hex>` with the digest from step 1.

```sh
export CONTROL_PLANE_ENDPOINT_HOST=172.22.0.10
export CONTROL_PLANE_VIP_INTERFACE=enp1s0
export INSPECTION_IMAGE_URL=http://172.22.0.1/inspector
export TARGET_IMAGE_URL=http://172.22.0.1/images/ubuntu-2404-kube-v1.37.1.raw
export TARGET_IMAGE_DIGEST=sha256:<hex>
export SSH_PUBLIC_KEY="$(cat ~/.ssh/id_ed25519.pub)"

bin/clusterctl-v1.13.8 generate cluster ubuntu \
  --from ../beskar7/templates/cluster-template.yaml \
  --target-namespace dev-env-hosts \
  --kubernetes-version v1.37.1 \
  --control-plane-machine-count 1 \
  --worker-machine-count 2 > /tmp/ubuntu.yaml

kubectl apply -f /tmp/ubuntu.yaml
```

| Value | Why |
|---|---|
| `172.22.0.10` | A free address on the provisioning network, outside the DHCP range `172.22.0.100` to `172.22.0.199`. kube-vip claims it for the Kubernetes API. |
| `enp1s0` | The hosts' NIC as Ubuntu names it. |
| `v1.37.1` | Must be exactly the version of the kubelet in the image. |
| `dev-env-hosts` | The cluster must be in the namespace of the `PhysicalHost`s. |

## 4. Watch the hosts come up

```sh
watch kubectl -n dev-env-hosts get physicalhosts,machines,beskar7machines
```

Beskar7 powers each host on, inspects it, writes the image and reboots it into Ubuntu. The workers start once the
control plane is initialized.

To see a host's screen:

```sh
virtctl -n dev-env-hosts vnc fake-0
```

The VNC session drops when the host reboots. Run the command again to reconnect.

## 5. Install a pod network

Do this once the control plane is initialized. Its Node stays `NotReady` until a pod network is installed.

The provisioning network exists only inside the kind node, so run kubectl for the new cluster from there:

```sh
bin/clusterctl-v1.13.8 get kubeconfig ubuntu -n dev-env-hosts > ubuntu.kubeconfig
docker cp ubuntu.kubeconfig beskar7-dev-control-plane:/root/ubuntu.kubeconfig
docker exec beskar7-dev-control-plane kubectl --kubeconfig /root/ubuntu.kubeconfig apply \
  -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml
```

Flannel's default pod network, `10.244.0.0/16`, is also the template's default. For another one, set `POD_CIDR` in
step 3 and change it in the Flannel manifest too.

`ubuntu.kubeconfig` gives admin access to the cluster. Git ignores `*.kubeconfig`, so it is not committed.

## 6. Check the cluster

```sh
docker exec beskar7-dev-control-plane kubectl --kubeconfig /root/ubuntu.kubeconfig get nodes -o wide
docker exec beskar7-dev-control-plane kubectl --kubeconfig /root/ubuntu.kubeconfig get pods -A
```

The control plane turns `Ready` shortly after Flannel starts. The workers join as their hosts finish provisioning.

## Delete the cluster

```sh
kubectl -n dev-env-hosts delete cluster ubuntu
```

This deletes the machines and releases the hosts. Delete the `Cluster` itself, not `/tmp/ubuntu.yaml`: Cluster API
needs the other objects while it tears the machines down.

## Troubleshooting

| Symptom | Check |
|---|---|
| A machine waits with `NoMatchingPhysicalHost` | The `node-role` labels from step 2, and that a matching host is `Available`. |
| The control plane boots but never initializes | The NIC name. Log in with `docker exec` and SSH is not set up in the kind node, so use the VNC console to read the boot messages, and compare the name with `CONTROL_PLANE_VIP_INTERFACE`. |
| Nodes stay `NotReady` | The Flannel pods in the `kube-flannel` namespace. |
| A host is stuck | `kubectl -n dev-env-hosts describe physicalhost fake-0` and `kubectl -n capb7-system logs deployment/capb7-controller-manager`. |
