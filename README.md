# beskar7 dev-env

A kind cluster with Cluster API, [Beskar7](https://github.com/beskar7/beskar7) and VM-backed bare metal hosts on an
Open vSwitch L2 network. Use it to develop and try Beskar7 without real servers.

> [!WARNING]
> For local development only. It runs privileged containers, uses fixed, publicly known passwords for the BMCs, the
> Kairos console and Forge, and serves OS images over plain HTTP. Do not run it on a shared or internet-facing machine.

```sh
make dev              # bring everything up, released Beskar7 and inspector
make beskar7          # rebuild your Beskar7 checkout and reinstall it
make inspector        # rebuild your inspector checkout and serve it
make image            # build the Kairos disk and upload it to the boot service
make machine          # boot a host into it, make machine-delete releases it
make kubeadm          # create a kubeadm cluster, see docs/kubeadm.md
make forge            # install Forge, the web console
make down
```

## Requirements

- Linux with Docker. `/dev/kvm` is optional, without it the VMs run in slow software emulation.
- The `openvswitch` kernel module. `make dev` loads it, if that fails run `sudo modprobe openvswitch`.
- Go, `make`, `kubectl`, `curl` and `envsubst` (package `gettext`). kind, Helm, clusterctl and yq are downloaded to
  `bin/`.
- 4Gi of free memory per running host, so 12Gi for a three-host cluster, on top of the kind cluster itself.
- For `make image` without `FILE`: an amd64 machine, `sudo`, `sgdisk`, and an
  [AuroraBoot](https://github.com/kairos-io/AuroraBoot) checkout, v0.29.0 or later, in
  `$GOPATH/src/github.com/kairos/auroraboot` or wherever `AURORABOOT_SRC` points.

## Checkouts

`make dev` needs no checkouts, only `make beskar7`, `make inspector` and `make forge FORGE_DEV=true` do. They default to
`$GOPATH/src/github.com/beskar7/{beskar7,beskar7-inspector,forge}`, set `BESKAR7_DIR`, `INSPECTOR_DIR` and
`FORGE_DIR` for other paths.
`make dev BESKAR7_DEV=true INSPECTOR_DEV=true` uses them from the start.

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
| [`examples/hostpool`](examples/hostpool) | `hostpool` | `hostpool-0`, see [Host pools](#host-pools) |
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

## Host pools

A [`PhysicalHostPool`](https://github.com/beskar7/beskar7/blob/main/docs/physicalhostpool.md) lets machines claim hosts
that live in another namespace. Beskar7 has pools off by default, this dev env turns them on.

`examples/hostpool` needs a Beskar7 newer than v0.16.1 and the current boot service, so update both first:

```sh
make beskar7
make boot                   # or make inspector, when you use your inspector checkout
kubectl apply -f examples/hostpool/pool.yaml
kubectl create -f examples/hostpool/hosts.yaml
kubectl -n hostpool get physicalhosts -w
```

The host boots the inspector twice before it can be claimed: `Cleaning` wipes it, then `Onboarding` inspects it
(`inspection.policy: OnRegistration`). Both run again after every release. Read the report with:

```sh
kubectl -n hostpool get physicalhost hostpool-0 -o jsonpath='{.status.inspectionReport}'
```

To claim the host from the namespace `hostpool-tenant`, with the digest `make image` prints:

```sh
TARGET_IMAGE_DIGEST=sha256:<hex> envsubst '${TARGET_IMAGE_DIGEST}' < examples/hostpool/machine.yaml | kubectl apply -f -
```

To remove the example, delete the machine first, the pool stays until no host is claimed through it:

```sh
kubectl -n hostpool-tenant delete machine hostpool-machine-0
kubectl delete -f examples/hostpool/pool.yaml
kubectl -n hostpool delete physicalhosts --all
kubectl delete -f examples/hostpool/hosts.yaml
```

## Forge

[Forge](https://github.com/beskar7/forge) is the web console for Beskar7. It is optional and not part of `make dev`:

```sh
make forge                  # the release
make forge FORGE_DEV=true   # your checkout, run it again after a change
kubectl --context kind-beskar7-dev -n forge port-forward svc/tls-proxy 8443
```

Open <https://localhost:8443>, accept the self-signed certificate and sign in as `admin` / `forge-dev-password`. The
account is cluster-admin. It is created once: later runs keep the accounts, delete the Secret `forge-local-accounts` and
run `make forge` again to reset them.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Open issues in [beskar7/beskar7](https://github.com/beskar7/beskar7/issues) and
pull requests here. Report vulnerabilities as [SECURITY.md](SECURITY.md) describes, and follow the
[Code of Conduct](CODE_OF_CONDUCT.md).

## License

[Apache License 2.0](LICENSE)
