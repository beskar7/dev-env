# Create a Kairos cluster with k0s

Creates the cluster `kairos` from [`examples/kairos`](../examples/kairos): k0s v1.34.8+k0s on
Kairos.

Read [Cluster API in the dev env](capi.md) first and run `make dev`. Run every command from the root of this repo.

## 1. Build and upload the image

`make image` without `FILE` builds a Kairos image with kubeadm, which does not work here. Build one with k0s and
Beskar7's start gate and provider ID stages, as in
[Building a target image](https://github.com/beskar7/beskar7/blob/main/docs/building-images.md). Then:

```sh
make image FILE=/path/to/kairos-k0s.raw NAME=kairos-k0s.raw
```

The last line prints the digest you need in step 2:

```
==> uploaded http://172.22.0.1/images/kairos-k0s.raw sha256:<hex>
```

## 2. Create the hosts and the cluster

Create the hosts once, they stay when you delete the cluster:

```sh
kubectl --context kind-beskar7-dev create -f examples/kairos/hosts.yaml
```

Then the cluster:

```sh
export TARGET_IMAGE_DIGEST=sha256:<hex>
export SSH_PUBLIC_KEY="$(cat ~/.ssh/id_ed25519.pub)"

bin/clusterctl-v1.13.9 generate yaml --from examples/kairos/cluster.yaml \
  | kubectl --context kind-beskar7-dev apply -f -
```

[Watch the hosts come up](capi.md#watch-the-hosts-come-up). Only the control plane starts, the workers wait for step 3.

Values in the template worth knowing:

| Value | Why |
|---|---|
| `172.22.0.11` | A free address on the provisioning network, outside the DHCP range `172.22.0.100` to `172.22.0.199`. kube-vip claims it for the Kubernetes API. |
| `enp1s0` | The hosts' NIC as Kairos names it. kube-vip announces the address on it. |

The Kairos provider sets up kube-vip only with 3 or 5 control planes. With one, the template does it itself: `files`
adds the address to the API server's cert and `manifests` deploys kube-vip. With 3 or 5, remove both and set
`spec.ha.vip` on the `KairosControlPlane` instead.

## 3. Create the worker token

The workers join with a token from the running control plane. Once it is up:

```sh
ssh -o ProxyCommand="docker exec -i beskar7-dev-control-plane bash -c 'exec 3<>/dev/tcp/%h/%p; cat <&3 & exec cat >&3'" \
  kairos@172.22.0.11 'sudo k0s token create --role=worker' | tr -d '\n' > worker-token
kubectl --context kind-beskar7-dev -n kairos create secret generic kairos-worker-token \
  --from-file=token=worker-token
rm -f worker-token
```

SSH goes through the kind node, the only place that reaches the provisioning network. The token must not end in a
newline, which `tr` takes care of.

The workers continue on their own. k0s brings its own pod network, so there is none to install. To see the Nodes, see
[Access the cluster](capi.md#access-the-cluster).

## Troubleshooting

| Symptom | Check |
|---|---|
| `no matches for kind "KairosControlPlane"` | The Kairos providers are missing, see [What is installed](capi.md#what-is-installed). |
| The control plane waits on `KubeconfigReady` | The node could not push its kubeconfig to the kind cluster. Run `make capi` to set the address again, and recreate the cluster. |
| Nothing answers on `172.22.0.11` | The NIC name. Log in on the VNC console, compare `ip link` with `vip_interface` in the template, and check the kube-vip pod with `sudo k0s kubectl -n kube-system get pods`. |
| The workers never start | The `kairos-worker-token` Secret from step 3. |

For anything else, see [Cluster API in the dev env](capi.md#troubleshooting).
