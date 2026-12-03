# Rex

Rex runs as an app on the Mac and as a personal server on scylla, prostagma
and eltoro, which the Mac reaches over SSH. Both come from Superlogical's public
downloads. The native Linux client is still in early access, so nothing here
installs it.

## macOS client

`nix/packages/rex-client.nix` installs `Rex.app` from the public stable DMG.
`./update --apply` reads the stable Sparkle feed
(`https://blob.superlogical.com/public/rex-app/stable/appcast.xml`) and bumps
the version and hash like any other package. The app runs from the read-only
Nix store, so `nix/hosts/carters-macbook-pro/default.nix` turns off Sparkle's
own update checks.

New local terminals launch zsh using the same Nix executable as Ghostty,
without changing the account's login shell. This is managed in
`nix/hosts/carters-macbook-pro/default.nix` through Rex's macOS preference
`Workspace.terminalStartupCommand`, not through `init.lua`. It applies to
new local tabs and splits; existing terminals and remote hosts are unchanged.

## Linux servers

`nix/modules/nixos/rex.nix`, imported by scylla, prostagma and eltoro, uses the
Home Manager module from Rex's public flake (the `rex` input,
`https://pkgs.superlogical.com/rex/nix/stable.tar.gz`). It runs a
[personal server](https://www.superlogical.com/rex/docs/linux/server-modes#personal-server)
in the systemd user service `rex`, and lingering keeps it, and its sessions,
running while its account is logged out. It runs as carter, and on eltoro, which
has no carter account and whose admins work as root, as root
(`dotfiles.rex.user`). eltoro's egress fence covers only `hermes` and Nix
builds, so root's server is unrestricted.

Besides its Unix socket, the server listens on the host's tailnet addresses,
port 7297, through the system tailscaled (`tailnet://:7297`) rather than a
second, embedded Tailscale node, and the module opens that port on
`tailscale0`. Rex admits only the Tailscale account that owns the node, which
is how the iOS app reaches scylla and eltoro
(`scylla.dropbear-tortoise.ts.net:7297`). prostagma is a tagged node with no
owner, so owner-only admission would let nobody in, and widening it would let
every tailnet member and shared user in; `dotfiles.rex.tailnet = false` turns
its listener off and clients reach it over SSH. Its sshd also offers
`hmac-sha2-256`, which the iOS app needs.

The flake's lock records the exact release, and `./update --apply` moves it to
the newest stable release with the other inputs. A switch never restarts a
running server, because that ends every session, so after an update the server
keeps its old version, and its old listeners, until you restart it:

```sh
systemctl --user restart rex
```

The flake packages Rex's release binary and patches it to run on NixOS with the
repository's nixpkgs. The `rex` check (`.#checks.x86_64-linux.rex`) runs the
flake's own checks against that nixpkgs, which catches a patchelf that breaks
the binary.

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
remote terminal starts the account's login shell (bash for carter, Fish for
root on eltoro) unless the saved host sets a startup command
(Settings > Remote Hosts); for zsh on scylla, set it to
`/home/carter/.nix-profile/bin/zsh`. prostagma has no zsh. From a shell,
`rex -S ssh://carter@scylla ls` lists its sessions. The server's log is in
`journalctl --user -u rex` on the host.

## PATH

Each Rex terminal sets `REX_BIN_DIR` to the directory of its server's CLI.
NixOS and nix-darwin reset `PATH` at every shell start, so
`nix/modules/common.nix` puts a nonempty `REX_BIN_DIR` back in front for bash
and zsh on every host, `nix/modules/home/shell.nix` does it for Fish wherever
Home Manager sets up a shell, and `zsh/zshrc.zsh` for the workstations' zsh. This keeps the CLI matched to its server without adding empty
path entries outside Rex. See the
[upstream PATH guidance](https://www.superlogical.com/rex/docs/automate/cli#path).

## Configuration

`rex/init.lua` preserves Rex's defaults. On the Mac, Home Manager links it to
`~/.config/rex/init.lua`, so edits apply at once; on scylla and prostagma,
`programs.rex.config` copies it there at each switch. Edit that file to
customize Rex using the
[configuration guide](https://www.superlogical.com/rex/docs/customize/config).
If `XDG_CONFIG_HOME` or `REX_CONFIG` is set, Rex may read a different path.

Validate changes with `rex config check`, then apply them with
`rex config reload` on the machine running the server. Rex does not watch
the file for changes.
