# Cluster API in the dev env

How to create a Kubernetes cluster on fake bare metal hosts with Cluster API. This page covers what every cluster has in
common. For the steps, pick one:

| Guide | Example | Cluster | Namespace | Kubernetes API |
|---|---|---|---|---|
| [kubeadm](kubeadm.md) | [`examples/kubeadm`](../examples/kubeadm) | kubeadm on Ubuntu 24.04 | `kubeadm` | `172.22.0.10` |
| [Kairos](kairos.md) | [`examples/kairos`](../examples/kairos) | k0s on Kairos | `kairos` | `172.22.0.11` |

They share no hosts or addresses, so both can run at once. Each takes three VMs with 4Gi of memory.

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
bin/clusterctl-v1.13.9 init --config .cluster-api/clusterctl.yaml \
  --kubeconfig-context kind-beskar7-dev \
  --bootstrap kairos-io --control-plane kairos-io --wait-providers
make capi
```

## The examples

Each example is two files:

- `hosts.yaml`: one control plane host and two workers. Each is a VM, its Redfish BMC and a `PhysicalHost`, labelled
  `node-role: control-plane` or `node-role: worker`.
- `cluster.yaml`: Beskar7's own cluster template with the values of this dev env filled in. It picks the hosts by those
  labels.

Two values are yours to set, `TARGET_IMAGE_DIGEST` and `SSH_PUBLIC_KEY`. `clusterctl generate yaml` fills them in.

For another image, change `targetImageURL` and every Kubernetes version in the template. The version must be exactly
the one the image's kubelet reports.

## Create the hosts

After `make dev`, set `CLUSTER` to the example's name. It is also its namespace, and the commands below use it:

```sh
CLUSTER=kubeadm   # or kairos
kubectl config use-context kind-beskar7-dev
kubectl create -f "examples/$CLUSTER/hosts.yaml"
kubectl -n "$CLUSTER" wait physicalhosts --all --for=jsonpath='{.status.state}'=Available --timeout=5m
```

Use `create`, not `apply`: the BMC controls the VM's power, and applying the file again powers running hosts off.

## Watch the hosts come up

```sh
watch kubectl -n "$CLUSTER" get physicalhosts,machines,beskar7machines
```

Beskar7 powers each host on, inspects it, writes the image and reboots it into the new OS.

To see a host's screen:

```sh
virtctl -n "$CLUSTER" vnc "$CLUSTER-cp-0"
```

The VNC session drops when the host reboots. Run the command again to reconnect.

## Access the cluster

The provisioning network exists only inside the kind node, so run kubectl for the new cluster from there:

```sh
bin/clusterctl-v1.13.9 get kubeconfig "$CLUSTER" -n "$CLUSTER" > "$CLUSTER.kubeconfig"
docker cp "$CLUSTER.kubeconfig" "beskar7-dev-control-plane:/root/$CLUSTER.kubeconfig"
docker exec beskar7-dev-control-plane kubectl --kubeconfig "/root/$CLUSTER.kubeconfig" get nodes -o wide
```

The kubeconfig gives admin access to the cluster. Git ignores `*.kubeconfig`, so it is not committed.

## Delete the cluster

```sh
kubectl -n "$CLUSTER" delete cluster "$CLUSTER"
```

This deletes the machines and releases the hosts, which you can use again. Delete the `Cluster` itself, not
`cluster.yaml`: Cluster API needs the other objects while it tears the machines down.

To remove the hosts too, delete the `PhysicalHost`s first, while their BMCs still answer:

```sh
kubectl -n "$CLUSTER" delete physicalhosts --all
kubectl delete -f "examples/$CLUSTER/hosts.yaml"
```

## Troubleshooting

| Symptom | Check |
|---|---|
| A machine waits with `NoMatchingPhysicalHost` | That the hosts are created and `Available`. |
| A host is stuck | `kubectl -n "$CLUSTER" describe physicalhosts` and `kubectl -n capb7-system logs deployment/capb7-controller-manager`. |
