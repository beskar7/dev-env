# Security Policy

`dev-env` follows the Beskar7 [security policy](https://github.com/beskar7/beskar7/blob/main/SECURITY.md), which covers
how to report a vulnerability and how a report is handled.

**Please do not open a public issue for a security vulnerability.** Report it privately through
[GitHub Security Advisories](https://github.com/beskar7/beskar7/security/advisories/new) in the `beskar7` repository.

This repository has no releases. Fixes go to `main`.

## Insecure by design

The dev env is for local development only. Do not run it on a shared or internet-facing machine. These are known and not
vulnerabilities:

- fixed, publicly known passwords for the BMCs, the Kairos console and Forge
- a Forge account with cluster-admin rights on the dev cluster
- privileged containers
- OS images and boot files served over plain HTTP and TFTP, and image uploads without authentication

Do report a problem that reaches beyond the dev env, for example one that also affects Beskar7, the inspector or Forge.
