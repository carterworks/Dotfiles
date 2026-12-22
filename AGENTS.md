# Repository instructions

- Delete before you add. `./lint` holds the repository to a line budget; when you hit it, remove something, never raise the budget.
- Run `nix flake check` before you say a change is done; it is everything CI checks except the host builds.
- Write no documentation, plans, reports or new Markdown, and no comment that code, a name or an assertion could replace. A comment is one line that says why.
- When a mistake is worth preventing, add a lint, an assertion or a type, not a paragraph here.
- Add a test only where a silent failure would lose data, leak a secret or open a network boundary. Prove everything else by running it.
- Change behaviour by editing what is there. No compatibility shims, unused options or flags, or code for a case that does not exist.
- Read `TODO.md` before starting work. When you finish a task it lists, mark it `[x]` after validating it and add the follow-up work it leaves, one line each; its entries are a backlog, not authorization to do anything you were not asked to.
- Secrets live encrypted in `secrets/fnox.toml`, and a service gets one only through `nix/modules/nixos/secrets.nix`, never by hand on a host or in the Nix store.
- Get a fresh review after each self-contained step (a new file, a module, a fix), not one large review at the end.
- Act without asking unless a change can lose data, cannot be reverted and cannot be verified automatically.
- Merge a pull request only when the owner asks you to merge that one; the owner merges the rest.
- `./status fleet` shows pending updates, failed units and drift; `--help` lists its flags.
