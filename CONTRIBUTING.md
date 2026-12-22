# Contributing to dev-env

`dev-env` is part of the Beskar7 project. The project's
[contribution guide](https://github.com/beskar7/beskar7/blob/main/CONTRIBUTING.md) applies here, including the DCO
sign-off on every commit and the rules for AI-assisted contributions. This page adds what is specific to the dev env.

## Issues

Open issues about the dev env in [`beskar7/beskar7`](https://github.com/beskar7/beskar7/issues). Report a vulnerability
privately, as [SECURITY.md](SECURITY.md) describes. Pull requests for the dev env go to this repository.

## Before you open a pull request

The [README](README.md#requirements) lists what you need installed.

```sh
make test   # the boot service tests
make dev    # bring the environment up, safe to run again
```

The tests cover only the boot service in `boot/`. If you change a script, a manifest, an image or an example, run the
`make` targets it affects and say in the pull request which ones you ran.

## Changes that need extra care

- **Versions.** Beskar7 and the inspector must speak the same contract version, so bump them together. The Cluster API
  version is set in both the `Makefile` and `scripts/common.sh`, and matches Beskar7's `go.mod`.
- **Repeat runs.** Every step of `make dev` must be safe to run again on an existing cluster.
- **Hosts.** Every host needs its own MAC address, across all examples.
- **Credentials.** Commit only throwaway dev credentials, never real ones.
