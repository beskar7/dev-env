# beskar7 dev-env

A kind cluster with Cluster API, Beskar7 and VM-backed bare metal hosts on an Open vSwitch L2 network.

```sh
make dev              # bring everything up, released Beskar7 and inspector
make beskar7          # rebuild your Beskar7 checkout and reinstall it
make inspector        # rebuild your inspector checkout and serve it
make image            # build the Kairos disk and upload it to the boot service
make machine          # boot fake-0 into it, make machine-delete releases it
make down
```

Checkouts default to `$GOPATH/src/github.com/beskar7/{beskar7,beskar7-inspector}`. `make dev BESKAR7_DEV=true
INSPECTOR_DEV=true` uses them from the start.

## Workflow

1. `make dev`, the hosts come up enrolled as `PhysicalHost`s and powered off
2. `make image`, or `make image FILE=... NAME=...` for an image you already have
3. `make machine`: Beskar7 claims `fake-0`, powers it on, inspects it, writes the image and reboots it into it
   (console login `kairos` / `kairos`). Another host: `make machine MACHINE_HOST=fake-1`
   A cloud-init image instead of Kairos: `make image FILE=... NAME=...` with a raw cloud image (`qemu-img convert -O raw`
   a qcow2 first), then `make machine NAME=... LAYOUT=Generic`
4. changed Beskar7 or the inspector? `make beskar7` or `make inspector`, `make machine-delete` and `make machine` again

To turn the three hosts into a cluster, see [Cluster API](docs/capi.md), then [kubeadm](docs/kubeadm.md) or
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
| `hosts` | `COUNT` VMs (default 3) with Redfish BMCs and NICs `02:00:00:00:00:0X` on the provisioning VLAN, each enrolled as a `PhysicalHost` |

The boot service serves the inspector and OS images (`make image`).

## Hosts

Each host `fake-N` gets a `PhysicalHost` labelled `dev.beskar7.io/host: fake-N`, its BMC at
`http://fake-N-virtbmc.dev-env-hosts.svc.cluster.local` and the `dev.beskar7.io/boot-mac-address` annotation the boot
service maps a PXE boot by. `make hosts ENROLL=false` skips the `PhysicalHost`s, to enroll them yourself.
