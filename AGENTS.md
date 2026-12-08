# Repository instructions

- Read `TODO.md` before starting work. When you finish a task it lists, mark it `[x]` after validating it and add the follow-up work it leaves; its entries are a backlog, not authorization to do anything you were not asked to.
- Secrets live encrypted in `secrets/fnox.toml`, and a service gets one only through `nix/modules/nixos/secrets.nix`, never by hand on a host or in the Nix store.
- Get a fresh review after each self-contained step (a new file, a module, a fix), not one large review at the end.
- Act without asking unless a change can lose data, cannot be reverted and cannot be verified automatically.
- Merge a pull request only when the owner asks you to merge that one; the owner merges the rest.
- Use `./status` (`fleet-status` on PATH; `--help` for flags) to check host update state, pending updates, failed units, or fleet drift (`./status fleet`, `--json`, `--exact`).
