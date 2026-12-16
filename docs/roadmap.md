# Roadmap

## Before first real use (TODOs)

- [x] Verify the clone URLs in `mani.yaml` (all four match the cloned repos' `origin`, checked 2026-12-15)
- [x] BE: fill `scopes.proto` and `scopes.be` commands in `workspace.yaml`, including how BE consumes a local proto checkout
- [x] QA: confirm `scopes.qa.scope_dirs` and its commands (verified by QA)
- [ ] Fill the first rows of `docs/system-map.md`

## Later

- Move the config repo from the owner's personal account to the `bfi-finance` org once the proof of concept works. Only the `url` in `mani.yaml` and the `BACKOFFICE_CONFIG_REPO` default in `scripts/env.sh` change.
- Move the workspace repo (`dimasbfi/backoffice-hub`) to the `bfi-finance` org, and the `fullstack` plugin to its own repo when other teams want it.
