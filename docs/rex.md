# Rex

Rex runs as an app on the Mac and as a personal server on scylla, prostagma
and eltoro, which the Mac reaches over SSH. Both come from Superlogical's public
downloads. The native Linux client is still in early access, so nothing here
installs it.

## macOS client

`nix/packages/rex-client.nix` installs `Rex.app` from the public stable DMG,
and `./update --apply` bumps it from the stable Sparkle feed. The app runs from
the read-only Nix store, so Sparkle's own update checks are off. New local
terminals launch Fish through Rex's `Workspace.terminalStartupCommand`
preference in `nix/hosts/carters-macbook-pro/default.nix` ([Shell](shell.md)).

## Linux servers

`nix/modules/nixos/rex.nix` runs a
[personal server](https://www.superlogical.com/rex/docs/linux/server-modes#personal-server)
from Rex's public flake (the `rex` input) as a lingering systemd user service,
as carter, and as root on eltoro, which has no carter account
(`dotfiles.rex.user`). eltoro's egress fence covers only `hermes` and Nix
builds, so root's server is unrestricted. Scylla and eltoro also listen on
their tailnet addresses, port 7297, for the iOS app; prostagma, a tagged node,
does not (see `nix/hosts/prostagma/default.nix`), and clients reach it over SSH.

The flake's lock records the exact release, and `./update --apply` moves it to
the newest stable release with the other inputs. A switch never restarts a
running server, because that ends every session, so after an update the server
keeps its old version, and its old listeners, until you restart it:

```sh
systemctl --user restart rex
```

The `rex` check (`.#checks.x86_64-linux.rex`) runs the flake's own checks
against this repository's nixpkgs, which catches a patchelf that breaks the
binary.

To check a host after a deploy:

```sh
ssh carter@scylla systemctl --user status rex
ssh carter@scylla rex version
```

Then, in Rex for Mac, choose **Add Remote Host…** and enter
`ssh://carter@scylla` (or `ssh://carter@prostagma`, `ssh://root@eltoro`), or
on the iPhone, `<host>.dropbear-tortoise.ts.net:7297` (prostagma:
`ssh://carter@prostagma.dropbear-tortoise.ts.net`, with a key its
`authorizedKeys` trusts). A
remote terminal starts the account's login shell (bash) unless the saved host sets a startup command
(Settings > Remote Hosts); for Fish on scylla, set it to
`/run/current-system/sw/bin/fish`. From a shell,
`rex -S ssh://carter@scylla ls` lists its sessions. The server's log is in
`journalctl --user -u rex` on the host.

## PATH

Each Rex terminal sets `REX_BIN_DIR` to the directory of its server's CLI, and
NixOS and nix-darwin reset `PATH` at every shell start, so
`nix/modules/common.nix` (bash) and `nix/modules/home/shell.nix` (Fish) put it
back in front. See the
[upstream PATH guidance](https://www.superlogical.com/rex/docs/automate/cli#path).

## Configuration

Edit `rex/init.lua` using the
[configuration guide](https://www.superlogical.com/rex/docs/customize/config).
The Mac links it, so edits apply at once; the Linux servers copy it at each
switch.

Validate changes with `rex config check`, then apply them with
`rex config reload` on the machine running the server. Rex does not watch
the file for changes.
