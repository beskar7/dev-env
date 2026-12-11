# Open vSwitch for the fake switch, same as baby-kmetal's docker/ovs/Dockerfile.
# The openvswitch kernel module must be loaded on the host; install.sh loads it through the kind node.
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        openvswitch-switch \
        openvswitch-common \
        iproute2 \
        ca-certificates \
    && rm -rf /var/lib/apt/lists/*

RUN mkdir -p /etc/openvswitch /var/run/openvswitch /var/log/openvswitch

# ovsdb-server and ovs-vswitchd are started by the Deployment, one per container.
CMD ["/bin/bash"]
