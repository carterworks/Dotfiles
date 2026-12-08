# Raspberry Pi

The Raspberry Pi (`raspberrypi`, LAN `192.168.5.230`, a DHCP address the router
must keep reserved) is a Debian 13 trixie arm64 host, not a NixOS machine. It is
the LAN print server: CUPS shares the Epson ET-2988 as `Epson_ET_2988`, and
`ipp-usb` exposes the printer over USB. It also runs Avahi and Tailscale, plus
two user services, Caddy and copyparty. `infra/raspberrypi/` brings the host's
packages, system units and one CUPS drop-in under OpenTofu, import-first. The
provider is not official: it logs in over SSH and drives `apt` and `systemctl`
directly (see [Provider](#provider)).

The login is `carter` with `~/.ssh/bitwarden`; sudo needs no password. The login
shell is fish, so send multi-line scripts as
`ssh … bash -s <<'REMOTE' … REMOTE`. OpenTofu reaches the host over the LAN
address in `nix/lib/fleet.nix`, not over the tailnet, and verifies the host key
from `~/.ssh/known_hosts`; no host key or tailnet address is stored here.

## Run it

From the main checkout on scylla, `~/.config/dotfiles`, which alone holds the
state (see [State](#state)). The wrapper refuses to run in a linked worktree,
which has no state and would start a second one:

```bash
infra/raspberrypi/tofu init      # once, and after a provider bump
infra/raspberrypi/tofu plan
infra/raspberrypi/tofu apply     # only after reading the whole plan
```

The first `apply` imports the resources that already exist; it must report
`11 to import, 0 to add, 0 to change, 0 to destroy`. A later `plan` must say
`No changes. Your infrastructure matches the configuration.`

`./status fleet` (or `./status raspberrypi`) also plans the Pi, read-only, and
reports it as `in sync`, `drifted` (with the plan's summary) or `plan failed`;
the last two make it exit 1. `plan failed` also covers an unreachable Pi, SSH
host-key verification and a missing fnox age key. `RASPBERRYPI_TOFU` overrides
the wrapper's path, which the tests use. Like TrueNAS, it is compared with the
main checkout's configuration and state, even when `./status` itself runs from a
worktree. Before the first apply, `./status` reports `11 to import`; after it,
a clean host.

`tofu validate`, `tofu fmt -check` and `init -backend=false` work in a worktree.
Do not point a worktree at the real state or apply with a throwaway one.

## Provider

[`labbs/linux`](https://github.com/Labbs/terraform-provider-linux) 1.3.0 is the
smallest provider that can represent what is actually on this host with
`import` blocks and a no-op plan. It is agentless: it runs `/bin/sh` commands
over SSH, with `sudo = true`, so every command runs as root, and it reads a
resource back so an import can be compared with the configuration. It manages the three
kinds this host needs: `linux_package` (apt), `linux_file` and
`linux_systemd_unit`. All three import by a stable ID (package name, path, unit
name) and support `prevent_destroy`.

The alternatives were rejected because they cannot both import and stay
read-only:

- `dlarochette/systemd` assumes root SSH and has no sudo; it manages units,
  drop-ins, networkd and resolved, but no packages or arbitrary files.
- `blechschmidt/sysutils` has no remote mode: Terraform runs on the managed
  host, which would put the state on the Pi and break the state convention.
- `loafoe/ssh` runs commands and copies files with no import and no read-back,
  so it cannot produce an import-first, no-op plan.
- A CUPS provider exists ([`harryvince/cups`](https://github.com/harryvince/terraform-provider-cups)
  0.1.0) and can import a queue, but it is a proof of concept that warns against
  active production queues: it manages only the name, device URI, description
  and location, not sharing, enablement or accepting jobs, and omitting the
  description clears it. Adopting it could rewrite the working queue, so the
  queue is checked, not managed (see [What is not managed](#what-is-not-managed)).
- The Tailscale provider manages tailnet policy (ACLs, keys, DNS), not a host's
  services; the host's `tailscaled` unit is managed here instead.
- `null_resource`/remote-exec would only remember what it ran; it has no import
  and cannot detect drift, so a `plan` could never prove the host unchanged.

This is a young, single-maintainer provider. The version is pinned exactly and
the lock file is committed. Before bumping it, read the release notes and run
`plan` against this host; a provider change that wants to restart a unit is not a
no-op and needs its own review.

## Safety

- Every resource existed before OpenTofu: 7 packages, 3 system units and the
  CUPS drop-in. All 11 have an `import` block, so a lost state re-imports them.
- `prevent_destroy` guards every resource. Deleting a whole block removes the
  guard too, so stop managing something in the order under [State](#state).
- No resource has `triggers`. A no-op plan therefore restarts nothing, and in
  particular never restarts the print server. If the CUPS drop-in changes, apply
  writes the file but does not reload systemd or restart CUPS; do that by hand:
  `sudo systemctl daemon-reload && sudo systemctl restart cups`, then check
  `ss -lntH | awk '$4 ~ /:631$/ && $4 !~ /^(127\.|\[::1\])/ { f = 1 } END { exit !f }'` and
  `lpstat -p Epson_ET_2988`.
- `linux_package` is configured without a version, so any installed version is
  accepted and an apply never upgrades a package. Destroying one of these
  resources leaves the package installed because OpenTofu did not install it.
- `ipp-usb` is started by udev when the printer is plugged in and exits when
  it disconnects, so its unit is not managed at all; the package is. That keeps
  a plan from fighting the printer's power state.
- Read-only checks in `checks.tf` run on every plan: `lpstat`/`lpoptions`, `ss` and `grep`.
  If CUPS stops reporting the queue, port 631 stops listening, or
  `IdleExitTimeout` comes back in `cupsd.conf` (or that file is unreadable),
  the plan fails rather than
  reporting a clean host. Fix CUPS by hand first; a failing check blocks every
  apply on this host, which is the point while the print server is the host's
  job.
- Nothing here reboots, upgrades or reconfigures the host beyond those
  resources. OS upgrades, apt sources, users, sshd, Tailscale identity and the
  printer's own settings stay manual.

### The CUPS fix

The stock `cups.service` starts `cupsd -l`, its on-demand mode, which exits after
about 90 seconds of idle and drops port 631, so the LAN loses the print server.
The live fix is the drop-in in `files.tf`: `Type=simple` and
`ExecStart=/usr/sbin/cupsd -f`, which keeps `cupsd` in the foreground. The
on-demand setting is also gone from `/etc/cups/cupsd.conf`; the pre-change
backup, `/etc/cups/cupsd.conf.bak-20261206`, still has `IdleExitTimeout 60`.
`files.tf` manages the drop-in byte for byte, and `checks.tf` asserts that
`IdleExitTimeout` does not return. Adopting the host must not stop or restart
CUPS: the import plan leaves it running throughout.

## State

The state lives in `infra/raspberrypi/terraform.tfstate` on scylla, untracked and
encrypted with `RASPBERRYPI_TOFU_STATE_PASSPHRASE`, the same pbkdf2 + aes_gcm
setup as `infra/truenas/`, with `enforced = true` for both state and plans. The
wrapper decrypts the passphrase from fnox into its own environment, reads the
LAN address from `nix/lib/fleet.nix`, and runs OpenTofu from the flake's
nixpkgs.

A resource created by OpenTofu would have no `import` block; add one before
relying on a rebuilt state.

### Stop managing something

1. `infra/raspberrypi/tofu state rm '<address>'`
2. Delete its entry (or its block) from the configuration, with no `plan` or
   `apply` in between.

The order matters, as it does for TrueNAS. Deleting a block removes its
`prevent_destroy`, so a plan run before `state rm` would try to change what the
block managed. Removing only a `for_each` entry (a package or unit) is refused
by `prevent_destroy`, and keeping the entry after `state rm` re-imports it.

### A unit or file replaced by hand

The import IDs are the unit name, the package name and the file path. An
`import` block is ignored once its address is in the state. If a unit is
replaced, its name does not change, so no edit is needed; for a path that moves,
change its `id` in the configuration and make sure `plan` shows `import` for it,
never `create`.

## Secrets

| fnox key (admin) | Used for |
|---|---|
| `RASPBERRYPI_TOFU_STATE_PASSPHRASE` | Encrypting the state and plan files |

No SSH key was minted for this: the wrapper reuses carter's existing key at
`~/.ssh/bitwarden`, or the path in `RASPBERRYPI_SSH_KEY_PATH` when that
environment variable is set. The key is read by the provider from its path and
never written to the configuration or the state. The host key is verified from
`~/.ssh/known_hosts`; provisioning a new client means adding the Pi's host key
there by hand, not in this repository (host keys are not committed).

The wrapper reads the passphrase with `fnox get` and base64-decodes it, like
the TrueNAS wrapper does. Changing the fnox value without re-encrypting the
state leaves the existing state unreadable; remove the unreadable
`terraform.tfstate*` files (OpenTofu cannot refresh what it cannot decrypt),
then let the import blocks rebuild the state, reading the plan before applying.
A new passphrase is stored the same way as the TrueNAS one:

```bash
cd ~/.config/dotfiles
export FNOX_CONFIG_DIR=/var/empty FNOX_AGE_KEY_FILE="$HOME/.config/fnox/age.txt"
sfnox() { fnox --no-daemon -c ./secrets/fnox.toml "$@"; }
set -o pipefail
nix run nixpkgs#openssl -- rand -hex 32 | tr -d '\n' | base64 -w0 |
  sfnox set RASPBERRYPI_TOFU_STATE_PASSPHRASE -p admin >/dev/null
sfnox get RASPBERRYPI_TOFU_STATE_PASSPHRASE | base64 -d | wc -c   # 64
```

## What is managed

| Address | What |
|---|---|
| `linux_package.this` | `avahi-daemon`, `cups`, `cups-bsd`, `cups-client`, `cups-daemon`, `ipp-usb`, `tailscale` |
| `linux_systemd_unit.this` | `avahi-daemon`, `cups`, `tailscaled` |
| `linux_file.cups_service_override` | `/etc/systemd/system/cups.service.d/override.conf` |
| `data.linux_command.*` | Read-only assertions for the queue and its sharing, a non-loopback port 631 listener, and `IdleExitTimeout` |

As found on 2026-12-07: CUPS 2.4.10 on `:631` with queue `Epson_ET_2988`,
`ipp-usb` 0.9.23 on `:60000` (udev-started), Avahi 0.8, Tailscale 1.106.4,
Caddy on `:80` and copyparty on `:3923` as carter's user units. Obsidian Sync
was removed afterwards; its vault stays at `/home/carter/vault`.
`picoclaw-gateway.service` is installed but disabled and inactive.

## What is not managed

- **The CUPS queue.** A provider exists (`harryvince/cups` 0.1.0) but is a
  proof of concept for driverless queues, not sharing or enablement, and its own
  documentation says not to use it on an active production queue. So
  `Epson_ET_2988`, its driver, options, sharing and `/etc/cups/printers.conf`
  stay manual. `checks.tf` fails the plan if the queue disappears, stops being
  shared, or cupsd stops listening on port 631, so it cannot go missing silently.
- **`/etc/cups/cupsd.conf`.** Managing the whole file would overwrite CUPS's own
  edits; the one setting that matters, `IdleExitTimeout`, is asserted absent
  instead.
- **Caddy and copyparty.** They are `systemctl --user` services under carter;
  `linux_systemd_unit` drives the system manager through `sudo`, not a user
  manager. Their unit files live in `~/.config/systemd/user/` and stay manual.
- **The `ipp-usb` unit.** udev starts and stops it with the printer; only its
  package is managed. Its run state is not in `services.tf`, so a plan follows
  the hardware instead of starting a bridge with no printer attached.
- **`picoclaw-gateway`.** It is installed but was disabled and inactive at
  adoption, so nothing here asserts that it runs; a plan must not start or stop
  it.
- **Tailscale identity, ACLs and DNS.** The tailnet is managed in Tailscale's
  console; only the `tailscaled` unit is managed here.
- **The OS.** Debian upgrades, apt sources, users, sshd and the printer's own
  network and serial settings are outside this repository. No MAC address,
  serial number, Wi-Fi setting or tailnet address is recorded.
