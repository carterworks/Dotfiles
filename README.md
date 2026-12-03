# Dotfiles

One Nix flake for four machines.

| Host | What | Configuration | Updated by |
|---|---|---|---|
| `scylla` | NixOS desktop | `nix/hosts/scylla/` | `./install` on it |
| `carters-macbook-pro` | nix-darwin laptop (employer-owned) | `nix/hosts/carters-macbook-pro/` | `./install` on it |
| `prostagma` | NixOS LXC on Proxmox: media, photos, SSO, binary cache | `nix/hosts/prostagma/` | itself, nightly, from `release` ([auto-upgrade](docs/auto-upgrade.md)) |
| `eltoro` | NixOS LXC on Proxmox: a fenced Hermes agent | `nix/hosts/eltoro/` | itself, nightly, from `release` ([auto-upgrade](docs/auto-upgrade.md)) |

Shared modules are in `nix/modules/`: `nixos/common.nix` for every NixOS
host, `nixos/server.nix` for the two servers.

## How a change reaches the hosts

1. Push. [CI](.github/workflows/fleet.yml) builds every host and runs the flake
   checks.
2. On `main`, CI pushes what it built to the private
   [binary cache](docs/binary-cache.md) on prostagma, then moves the `release`
   branch to that commit. Until the cache's secrets are set, it skips both.
3. A nightly job runs `./update --apply`, merges the result into `main` once
   everything is green, and moves `release` to it once it is cached
   ([CI](docs/ci.md)).
4. prostagma and eltoro switch to `release` every night
   ([Server auto-upgrade](docs/auto-upgrade.md)). This stays off until the
   cache key is set.
5. On scylla and the Mac, run `./install`.

`./drift [ref]`, run from scylla, shows whether each NixOS host runs what
`release` (or `ref`) says it should, when it last switched, and how many of
its systemd units have failed.

## Deploy by hand

```bash
./install                     # this machine: scylla or the Mac
./install prostagma           # build here, activate there as carter with sudo
./install eltoro              # build here, activate there as root
./install eltoro dry-activate # any nixos-rebuild action; the default is switch
```

A remote deploy has the target fetch from its own caches and receives only the
rest over SSH. As with `./update`, the GitHub token comes from `GH_TOKEN`,
`GITHUB_TOKEN` or `gh auth token`; Nix gets it through `NIX_CONFIG`, never on a
command line, and root never gets it. `PROSTAGMA_HOST` and `ELTORO_HOST` override the SSH targets.

When a remote switch ends with a failed unit, `nixos-rebuild`'s last line asks
whether you forgot `--ask-elevate-password`. That line is generic; the unit
that failed is named a few lines above it.

To build a host without switching to it:

```bash
nix build --no-link .#nixosConfigurations.<host>.config.system.build.toplevel
```

## Update

`./update` reports the package and container image updates available and
changes nothing. `./update --apply` updates every flake input, regenerates
`agents/skills/generated/`, and bumps the packages in `nix/packages/` and the
`name:tag@sha256:…` images under `nix/hosts/`.

It never prompts and needs no terminal. Each change prints as one
`name old -> new` line, followed by `note:` lines worth a look (an image held
back from a new major version, a held package with a newer release, or an
image whose newest tag is ambiguous). It exits
3 if some items failed and keeps the updates that worked, and 1 if the updater
itself failed. The GitHub token comes from
`GH_TOKEN`, `GITHUB_TOKEN` or `gh auth token`; `nix`, `git`, `curl` and `jq`
must be on `PATH`.

An image moves only within its major version, because a new major usually
migrates the application's data one way; below 1.0 the second number counts
as the major. Take a new major deliberately with `./update --apply --majors`
and review that commit by hand.

A package whose `updateInfo` says `held = true` does not move either, because
a bad release of it would reach root on every server overnight; `fnox` is held
for that reason. Read its release notes, take it with `./update --apply --held`,
and review that commit by hand. The nightly never passes `--held`.

Inputs whose URL names a revision do not move: `hermes-agent` is held on
purpose (see TODO.md), and `hex` moves only with its package.

## Bootstrap

Every machine needs this repository at `~/.config/dotfiles`: Home Manager links
config files from there, and activation stops if the checkout is anywhere
else. `./install` picks the configuration by the machine's name
(`scutil --get LocalHostName` on macOS, the static hostname on NixOS), which
must match a flake host.

- **Mac**: install Nix with the
  [Determinate installer](https://github.com/DeterminateSystems/nix-installer),
  clone, and run `./install`. Without nix-darwin, it builds the configuration
  and activates it with its own pinned `darwin-rebuild`.
- **scylla**: install NixOS, clone, and, on new hardware, replace
  `nix/hosts/scylla/hardware.nix` with `nixos-generate-config --show-hardware-config`.
  Then `./install`.
- **A server**: create the container from the NixOS LXC template on Proxmox
  (`docs/eltoro.md` has the `pct create` line and the `/dev/net/tun`
  passthrough Tailscale needs) and authorize the admin key for root on it.
  A rebuilt server first gets its old SSH host keys back, so it can read its
  secrets ("Rebuilding a host with its old identity" in
  [Secrets](docs/secrets.md)). Then, from scylla:
  `PROSTAGMA_HOST=root@<address> ./install prostagma`, or
  `ELTORO_HOST=root@<address> ./install eltoro`. Finally run `tailscale up` on
  the server; no auth key is stored.

## By hand, by the owner

- What is left of the first rollout, in order: [Rollout](docs/rollout.md).
- Run `./install` on scylla and the Mac.
- Check `systemctl --failed` on the servers, or run `./drift`: a failed
  auto-upgrade notifies nobody.
- Add, rotate and enrol secrets ([Secrets](docs/secrets.md)).

## Runbooks

- [Rollout](docs/rollout.md): the owner's steps still to do, in order, to a
  fleet that runs unattended. Start here.
- [CI](docs/ci.md): the workflows, the nightly update, `release` and the trust
  roots
- [Binary cache](docs/binary-cache.md)
- [Server auto-upgrade](docs/auto-upgrade.md)
- [Secrets](docs/secrets.md): encrypted with fnox in `secrets/fnox.toml`
- [Bitwarden](docs/bitwarden.md): `rbw` on the workstations, and how agents unlock it
- [El Toro](docs/eltoro.md): onboarding, settings, the egress fence
- [Monitoring](docs/monitoring.md): the Beszel hub on prostagma and its agents
- [Jellyfin](docs/jellyfin.md): family access from the internet, and what protects it
- [TrueNAS](docs/truenas.md): the NAS's shares, ACLs, accounts and tasks, managed
  with OpenTofu from `infra/truenas/`
- [Rex](docs/rex.md): the macOS client, and the personal servers on scylla, prostagma and eltoro
- [Shell](docs/shell.md): Fish in terminals, and which programs start it
- [KDE](docs/kde.md): which KDE settings the repository holds, and how they
  reach scylla
- [History rewrite](docs/history-rewrite.md): removing the KDE application
  state from the public history
- [User services](docs/user-services.md): T3 Code and OpenCode, Obsidian Sync,
  Hex

## Config files

Home Manager links config files such as `hypr/*.lua`, `quickshell/` and
`bin/*` from the checkout, not from the Nix store, so edits take effect without
a rebuild and programs that rewrite their own config can. The KDE files in
`kde/` are the exception: `./install` copies their settings into the live
files instead ([KDE](docs/kde.md)).
Adding or removing a link takes `./install`. A new file in `bin/`,
`agents/skills/personal/`, `agents/skills/generated/` ([Agent skills](docs/agent-skills.md)), `hypr/` (`*.lua`) or
`quickshell/` gets its link once Git tracks it; the other links are listed in
`nix/modules/home/workstation.nix` (both workstations),
`nix/hosts/scylla/home.nix` and `nix/hosts/carters-macbook-pro/default.nix`.
