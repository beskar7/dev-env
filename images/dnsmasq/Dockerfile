# DHCP and TFTP for the fake provisioning VLAN, with Debian's UEFI iPXE (snponly.efi) as the TFTP boot file.
# snponly.efi drives only the NIC the firmware booted from, so iPXE's netX is always the provisioning NIC.
# debian:trixie-slim
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

RUN apt-get update && apt-get install -y --no-install-recommends dnsmasq-base ipxe \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /tftp \
    && cp /usr/lib/ipxe/snponly.efi /tftp/ipxe.efi

ENTRYPOINT ["dnsmasq", "--keep-in-foreground", "--log-facility=-", "--conf-file=/etc/dnsmasq/dnsmasq.conf"]
