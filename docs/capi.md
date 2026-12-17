# Cluster API in the dev env

How to turn the three fake hosts into a Kubernetes cluster with Cluster API. This page covers what every cluster has in
common. For the steps, pick one:

| Guide | Template | Cluster |
|---|---|---|
| [kubeadm](kubeadm.md) | [`examples/kubeadm/cluster.yaml`](../examples/kubeadm/cluster.yaml) | kubeadm on Ubuntu 24.04 |
| [Kairos](kairos.md) | [`examples/kairos/cluster.yaml`](../examples/kairos/cluster.yaml) | k0s on Kairos |

Run every command from the root of this repo.

## What is installed

`make dev` installs these in the kind cluster with `clusterctl init` (`scripts/capi.sh`):

| Provider | Used by |
|---|---|
| Cluster API core | both |
| kubeadm bootstrap and control plane | kubeadm |
| Kairos bootstrap and control plane | Kairos |

Beskar7, the infrastructure provider, comes from its Helm chart.

clusterctl v1.13 does not know the Kairos providers, so `.cluster-api/clusterctl.yaml` declares them and pins their
version. Pass `--config .cluster-api/clusterctl.yaml` to any clusterctl command that installs or upgrades providers.

A dev env created before the Kairos providers were added does not have them. Run `make down` and `make dev`, or add
them once:

```sh
bin/clusterctl-v1.13.8 init --config .cluster-api/clusterctl.yaml \
  --kubeconfig-context kind-beskar7-dev \
  --bootstrap kairos-io --control-plane kairos-io --wait-providers
make capi
```

## The templates

Both are Beskar7's own cluster templates with the values of this dev env filled in:

- One control plane on `fake-0`, workers on `fake-1` and `fake-2`. The templates pick hosts by name, so there is
  nothing to label.
- Everything is in `dev-env-hosts`, the namespace of the `PhysicalHost`s.

Two values are yours to set, `TARGET_IMAGE_DIGEST` and `SSH_PUBLIC_KEY`. `clusterctl generate yaml` fills them in.

For another image, change `targetImageURL` and every Kubernetes version in the template. The version must be exactly
the one the image's kubelet reports.

## Before you create a cluster

- `make dev` has finished and the hosts are `Available`:

  ```sh
  kubectl config use-context kind-beskar7-dev
  kubectl -n dev-env-hosts get physicalhosts
  ```

- No host is in use by `make machine`. If one is, run `make machine-delete` for it.
- No other cluster is running. Both templates use the same three hosts.

## Watch the hosts come up

```sh
watch kubectl -n dev-env-hosts get physicalhosts,machines,beskar7machines
```

Beskar7 powers each host on, inspects it, writes the image and reboots it into the new OS.

To see a host's screen:

```sh
virtctl -n dev-env-hosts vnc fake-0
```

The VNC session drops when the host reboots. Run the command again to reconnect.

## Access the cluster

The provisioning network exists only inside the kind node, so run kubectl for the new cluster from there. `CLUSTER` is
`kubeadm` or `kairos`:

```sh
CLUSTER=kubeadm
bin/clusterctl-v1.13.8 get kubeconfig "$CLUSTER" -n dev-env-hosts > "$CLUSTER.kubeconfig"
docker cp "$CLUSTER.kubeconfig" "beskar7-dev-control-plane:/root/$CLUSTER.kubeconfig"
docker exec beskar7-dev-control-plane kubectl --kubeconfig "/root/$CLUSTER.kubeconfig" get nodes -o wide
```

The kubeconfig gives admin access to the cluster. Git ignores `*.kubeconfig`, so it is not committed.

## Delete the cluster

```sh
kubectl -n dev-env-hosts delete cluster kubeadm   # or kairos
```

This deletes the machines and releases the hosts. Delete the `Cluster` itself, not the rendered manifest: Cluster API
needs the other objects while it tears the machines down.

## Troubleshooting

| Symptom | Check |
|---|---|
| A machine waits with `NoMatchingPhysicalHost` | That its host is `Available`, and not held by `make machine` or another cluster. |
| A host is stuck | `kubectl -n dev-env-hosts describe physicalhost fake-0` and `kubectl -n capb7-system logs deployment/capb7-controller-manager`. |
