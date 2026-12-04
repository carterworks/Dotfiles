# El Toro

A pet NixOS LXC on the Proxmox host **herodotus** (CT 102) running its own
[Hermes agent](https://github.com/NousResearch/hermes-agent). It is a normal
host in this flake: `nix/hosts/eltoro/default.nix` holds the configuration,
`nix/hosts/eltoro/egress.nix` holds the agent's network restrictions, and
`hermes-agent` is a flake input.

## Application workspace

Discord sessions work from `/var/lib/hermes/workspace`, a mutable Git repository
kept separate from Hermes's credentials and runtime state. Its own Nix flake pins
the development toolchain, and its `AGENTS.md` tells Hermes to use pnpm, Git,
ripgrep, and fd and to validate, commit, and push completed work. Application
projects live under `apps/`.

The repository remote and its write-enabled GitHub deploy key are configured
out of band. The system firewall allows GitHub and the npm registry.

## Deploy from Scylla

```sh
./install eltoro              # build locally on scylla, activate on the container
./install eltoro dry-activate # any nixos-rebuild action works, e.g. dry-run, boot, repl
```

(`eltoro` is on the tailnet as `eltoro.dropbear-tortoise.ts.net`; LAN IP
`192.168.4.34` is DHCP from vmbr0, so prefer the tailnet name.)

Once the binary cache is on, eltoro also upgrades itself every night to the
`release` branch; see [Server auto-upgrade](auto-upgrade.md).

## First-run agent onboarding

Run onboarding as the `hermes` user so it writes the service's
`/var/lib/hermes/.hermes/config.yaml`:

```sh
ssh root@eltoro   # resolves via the tailnet (the LAN IP is firewalled off)
runuser --pty -u hermes -- hermes auth login   # or however the agent wants to authenticate
runuser --pty -u hermes -- hermes              # interactive onboarding
systemctl start hermes-gateway hermes-dashboard
```

No LiteLLM/MCP servers are configured — authenticate when needed.

Never run `hermes` as root. With `HERMES_HOME` pointed at the service home it
reads configuration that the agent can write (see [Known gaps](#known-gaps)),
and it leaves root-owned settings the gateway cannot read (see
[Changing settings](#changing-settings)). Always use `runuser --pty -u hermes -- hermes …`.
`--pty` gives the command its own terminal: sharing root's, a process running
as hermes could inject keystrokes into root's shell on kernels that allow it
(TIOCSTI).

## Changing settings

Hermes runs as the `hermes` user, with settings in
`/var/lib/hermes/.hermes/config.yaml`. The file is user-owned and writable from
the CLI, gateway, and dashboard; NixOS repairs its ownership on deployment, on
boot, and once a minute without overwriting its contents. Credentials
(`fnox.toml`, `.env`, and `auth.json`) remain read-only inside the services.

The periodic repair matters: running `hermes` **as root** with `HERMES_HOME`
pointed at the service home (for example `hermes model` or an interactive TUI)
rewrites those settings as `0600 root:hermes`, which the unprivileged gateway
cannot read. It then silently
falls back to a default config and fails every turn with `No LLM provider
configured`, so Discord stops replying. The gateway does not exit when this
happens, so it used to stay broken until the next deploy; it now self-heals
within a minute. Run admin commands as `runuser --pty -u hermes -- …`, and if the
gateway goes quiet, check `journalctl -u hermes-gateway | grep 'Permission denied'`.

The agent can make the repair refuse whenever it likes, so a refusal is not a
failed deploy. During activation it prints a warning and the switch carries on;
the system has switched, so do not roll back, and inspect
`/var/lib/hermes/.hermes` instead. The once-a-minute
`hermes-settings-repair.service` does fail on a refusal, so it shows in
`systemctl --failed`.

Text to speech is off by disabling the `tts` toolset on each platform, as
`hermes`: `hermes tools disable tts --platform <name>`, done for Discord and the CLI.
Hermes has no "off" provider value, so `tts.provider` still names KittenTTS,
which this generation no longer has, and is unused. `/voice on` in Discord
would still attempt TTS directly and fail for lack of the provider (read from
Hermes's source, not tested).

Allowlists in `config.yaml` are editable settings, not a containment boundary.
The system-level network, privilege, and resource restrictions still apply.

Approval prompts are deliberately off — `approvals.mode: off` in
`config.yaml` and `HERMES_YOLO_MODE=1` on the gateway — because the agent runs
unattended and the real fence is the network: the container's egress firewall
plus the host-side Proxmox firewall (see [Egress firewall](#egress-firewall)
and [LAN isolation](#lan-isolation-host-enforced)). Hardline command blocks
still apply even in yolo mode.

Check settings permissions without modifying them:

```sh
bash tests/hermes-settings-writable
```

## Secrets and environment

Both Hermes units run through `fnox -c /var/lib/hermes/.hermes/fnox.toml exec --`
(see `nix/hosts/eltoro/default.nix`); secrets never come from Nix or Git.

If onboarding or a wizard writes a new secret into the plaintext `.env`,
re-import it and restart the services:

```sh
runuser --pty -u hermes -- sh -c 'cd /var/lib/hermes/.hermes && fnox import -i .env --provider age --force'
systemctl restart hermes-gateway hermes-dashboard
```

## Host-side notes

- Container was created from the NixOS LXC template on herodotus:
  `pct create 102 local:vztmpl/nixos-image-lxc-proxmox-26.05pre-git-x86_64-linux.tar.xz --hostname eltoro --ostype nixos --unprivileged 1 --memory 3072 --swap 512 --cores 2 --rootfs local-lvm:32 --features nesting=1 --net0 name=eth0,bridge=vmbr0,ip=dhcp --onboot 1 --startup order=3`
- `/dev/net/tun` must be passed through in `/etc/pve/lxc/102.conf` on herodotus
  for tailscale (same as prostagma).
- Snapshot before risky agent experiments: `pct snapshot 102 <name>` on
  herodotus.

## Egress firewall

`nix/hosts/eltoro/egress.nix` fences what the `hermes` user and Nix build users
(group `nixbld`) can reach, failing closed; its comments explain each rule and
`nix/tests/eltoro-egress.nix` exercises it. `systemctl stop firewall` stops the
agent, and starting the firewall again does not bring it back: run
`systemctl start hermes-gateway hermes-dashboard`.

```sh
nix build .#checks.x86_64-linux.eltoro-egress           # exercises the fence in VMs
nix build .#checks.x86_64-linux.hermes-settings-repair  # and the settings repair
```

### Deploying fence changes

Once the binary cache is on, a fence change reaches eltoro unattended, in the
nightly upgrade (see [Server auto-upgrade](auto-upgrade.md)). Three things
stand between such a change and an open fence:

- **The VM test.** CI runs `eltoro-egress` on every push, and `release` only
  moves to a commit whose checks passed.
- **Failing closed.** The switch reloads the firewall; during the reload, and
  after a failed one, the `hermes-egress-closed` catch-all rejects every new connection from the
  fenced users.
- **The start interlock.** The Hermes units refuse to start unless `OUTPUT`
  jumps to `hermes-egress` in both address families.

None of them sees state outside the repository: rules added to `OUTPUT` by
hand, or the Proxmox firewall. Deploy by hand with the checklist below:

- The first switch to the chain-based fence, from the generation before it. Its
  one-time migration needs the pre-flight `OUTPUT` check. Do it before the cache
  key is set, because setting the key turns on unattended upgrades. eltoro made
  this switch on 2026-11-10 without the checklist, by accident, and keeps that
  generation: two deploys from `main` that day passed the post-deploy check
  below.
- Any fence change you want to watch land, with a snapshot to return to.

After an unattended fence change, the post-deploy check below still confirms it
on the real host.

Before deploying:

- Take a Proxmox snapshot of the container (`pct snapshot 102 <name>` on
  herodotus). If SSH is lost, the Proxmox console is the way back in.
- On eltoro, run `iptables -S OUTPUT; ip6tables -S OUTPUT` and confirm nothing
  is there except rules this repo wrote. The one-time migration in `egress.nix`
  removes only rules naming the uplink or `tailscale0`; anything else stays.
- Keep a second SSH session open while you deploy.

After deploying, run `iptables -S OUTPUT; ip6tables -S OUTPUT` as root on
eltoro and expect only `-P OUTPUT ACCEPT` and `-A OUTPUT -j hermes-egress`.
Then, from another machine, open a fresh SSH login to eltoro and load the
dashboard over the tailnet (`http://eltoro:9119`).

Rolling back to a generation from before the catch-all existed while a reload
has failed leaves `hermes-egress-closed` hooked, since that generation never
removes it. Remove it by hand:

```sh
iptables -D OUTPUT -j hermes-egress-closed; ip6tables -D OUTPUT -j hermes-egress-closed
```

### Known gaps

- DNS exfiltration: hermes can send arbitrary names to the local resolver and
  MagicDNS, which forward them upstream as other users. Closing it needs a
  filtering resolver; not done.
- Running the `hermes` CLI as root with `HERMES_HOME` pointed at the service
  home reads configuration that hermes can write, which may let the agent run
  code as root. Run it as `runuser --pty -u hermes -- hermes …` instead.
- Shared CDN addresses in the allowlist (Cloudflare, Fastly) also reach other
  tenants on those addresses.
- Allowlisted addresses are open on every port and protocol, not only 443.
- Loopback is unrestricted, including the machine's own addresses: hermes can
  reach every local service.
- Every port Hermes listens on is reachable from the whole tailnet, because
  `tailscale0` is trusted for inbound traffic; the dashboard is one of them.
- The fence finds Nix builds by their `nixbld` group. An evaluation assertion
  keeps `build-users-group` and `auto-allocate-uids` from changing that, but
  the fence depends on build users keeping the group.

## LAN isolation (host-enforced)

Hermes runs as the unprivileged `hermes` user, so it cannot change the
container's own firewall. That firewall still sits inside the container, so it
falls if root there is compromised. The Proxmox firewall, enforced by the host
kernel from outside the container, holds even then. Both directions between
eltoro and the LAN (`192.168.4.0/22`) are blocked:

- herodotus: `pct set 102 -net0 ...,firewall=1` plus `/etc/pve/firewall/102.fw`
  (per-CT rules) and `/etc/pve/firewall/cluster.fw` (enables the datacenter
  firewall; `policy_in/out: ACCEPT` so only CT 102 is fenced).
- Internet egress still works: internet-bound packets are addressed to public
  IPs — the gateway (`192.168.4.1`) is only the next-hop MAC, so the LAN-dest
  drop rule never sees them. DNS goes to off-LAN AdGuard (`94.140.14.14/15`,
  inherited from DHCP); no LAN DNS dependency.
- Tailscale is unaffected: it's a userspace tunnel via `/dev/net/tun` inside
  the CT, so its packets never traverse eth0. UDP `41641` is allowed inbound
  from the LAN so tailnet peers keep direct connections (that port only ever
  terminates in tailscaled/WireGuard); otherwise peers fall back to DERP
  relays, which also work.
- Two PVE firewall gotchas (both hit during setup): per-CT rules are only
  compiled when the **datacenter** firewall is enabled, and a leading `|` in
  `102.fw` means the rule is *disabled*, not a pipe.
- If the CT is ever rebuilt, re-apply: the `firewall=1` net0 flag, `102.fw`,
  and `cluster.fw` above. Verify with
  `ssh herodotus -- iptables-save | grep veth102i0` (rules should reference
  `192.168.4.0/22`) and a failing `ssh eltoro -- ping -c1 192.168.4.1`.
