# Repository instructions

## Task tracking

- Read `TODO.md` before starting work to understand pending repository tasks.
- Keep `TODO.md` current when working on a listed task: add relevant follow-up work and mark completed items with `[x]` after validation.
- Treat TODO entries as a backlog, not authorization to perform unrelated work. Follow the user's requested scope.
- `TODO.md` holds tasks only, one or two lines each, under three headings: watch items (temporary pins and workarounds, each naming its file and its removal condition), follow-up work, and suggestions awaiting a decision. Steps the owner must perform in order belong in `docs/rollout.md`, and explanations belong in the runbooks under `docs/`.

## Agent harnesses

- Agent harnesses (Claude Code, Codex, OpenCode, Copilot CLI and the like) and T3 Code run only on the Mac and scylla. Never install, configure or launch them on another host, including TrueNAS: each one there needs its own logins.

## Secrets

- Secrets are managed and encrypted with fnox in this repository (`secrets/fnox.toml`).
- No secret is ever committed in plain text, placed by hand on a host, or written into the Nix store.
- A service that needs a secret gets it through the shared module, `nix/modules/nixos/secrets.nix`.
- See `docs/secrets.md` for adding, rotating and deploying secrets, and the commands that never put a value on screen.

## Reviews

- Review early and often: get a fresh review after each self-contained step (a new file, a module, a fix), not one large review at the end.

## When to ask the owner

- Act without asking unless a change meets all three: it is high risk (it can lose data), it cannot be reverted, and its success cannot be verified automatically. Otherwise make it, verify it, and report it.
- The owner merges pull requests; never merge one.
