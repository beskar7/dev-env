# boot-service

Small HTTP server the fake hosts boot from in the dev env. Runs on `http://172.22.0.1`.

- `GET /boot.ipxe` what dnsmasq hands to iPXE, it just chains to `/chain`
- `GET /chain?mac=` looks up the `PhysicalHost` by the `dev.beskar7.io/boot-mac-address` annotation and passes through its boot script from Beskar7
- `GET /inspector/vmlinuz`, `/inspector/initrd.img` the inspector
- `PUT /images/<file>` uploads an OS image and returns its digest, `GET` serves it

Code is in `server/`, tests in `test/`.
