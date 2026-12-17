# beskar7 dev-env

A kind cluster with Cluster API, Beskar7 and VM-backed bare metal hosts on an Open vSwitch L2 network.

```sh
make dev              # bring everything up, released Beskar7 and inspector
make beskar7          # rebuild your Beskar7 checkout and reinstall it
make inspector        # rebuild your inspector checkout and serve it
make image            # build the Kairos disk and upload it to the boot service
make machine          # boot a host into it, make machine-delete releases it
make kubeadm          # create a kubeadm cluster, see docs/kubeadm.md
make down
```

Checkouts default to `$GOPATH/src/github.com/beskar7/{beskar7,beskar7-inspector}`. `make dev BESKAR7_DEV=true
INSPECTOR_DEV=true` uses them from the start.

## Workflow

1. `make dev`
2. `make image`, or `make image FILE=... NAME=...` for an image you already have
3. `make machine`: creates the host `machine-0` the first time, then Beskar7 claims it, powers it on, inspects it,
   writes the image and reboots it into it (console login `kairos` / `kairos`)
   A cloud-init image instead of Kairos: `make image FILE=... NAME=...` with a raw cloud image (`qemu-img convert -O raw`
   a qcow2 first), then `make machine NAME=... LAYOUT=Generic`
4. changed Beskar7 or the inspector? `make beskar7` or `make inspector`, `make machine-delete` and `make machine` again

For a whole cluster, see [Cluster API](docs/capi.md), then [kubeadm](docs/kubeadm.md) or
[Kairos with k0s](docs/kairos.md).

## What gets installed

| Step of `make dev` | What |
|---|---|
| `cluster` | kind cluster `beskar7-dev` |
| `capi` | cert-manager, Cluster API core, the kubeadm providers and the Kairos ones (k0s, k3s), via `clusterctl init` with ClusterTopology on |
| `beskar7` | the Beskar7 chart, with a small ECDSA callback CA and the callback advertised on `https://172.22.0.1:8082` |
| `network` | Open vSwitch, ovs-cni and Multus: bridge `dev-switch`, the node on `172.22.0.1/24` on VLAN 100 |
| `kubevirt` | the KubeVirt core (one replica each) and KubeVirtBMC |
| `boot` | dnsmasq (DHCP, TFTP `ipxe.efi`) and the boot service (`/boot.ipxe`, `/inspector/*`, `/images/*`) on `172.22.0.1` |

The boot service serves the inspector and OS images (`make image`).

## Hosts

`make dev` creates no hosts. Each example brings its own, in its own namespace:

| Example | Namespace | Hosts |
|---|---|---|
| [`examples/machine`](examples/machine) | `machine` | `machine-0`, created by `make machine` |
| [`examples/kubeadm`](examples/kubeadm) | `kubeadm` | one control plane, two workers |
| [`examples/kairos`](examples/kairos) | `kairos` | one control plane, two workers |

A host in `hosts.yaml` is a VM, its Redfish BMC and the `PhysicalHost` that enrolls it. The boot service finds a host
by its `dev.beskar7.io/boot-mac-address` annotation, so every host needs its own MAC. A running host takes 4Gi of
memory.

Create `hosts.yaml` with `kubectl create`, not `apply`: applying it again powers running hosts off. To remove the hosts
of an example, delete its `PhysicalHost`s first, while their BMCs still answer:

```sh
kubectl -n machine delete physicalhosts --all
kubectl delete -f examples/machine/hosts.yaml
```
