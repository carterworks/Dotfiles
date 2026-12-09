# TODO

## Watch items

Temporary pins and workarounds, each with the condition for removing it.

- [ ] `infra/truenas/versions.tf`: drop `insecure = true` once TrueNAS serves a certificate for its tailnet name; until then TLS is unverified and the provider trusts whichever tailnet device answers as `truenas`.
- [ ] `nix/packages/t3code-cli.nix`: drop `dontStrip = true` once stripping keeps the embedded Node SEA payload; check `t3 --version` and `t3 serve`. On 2026-11-01, patchelf 0.19.2 still truncated the SEA `NOTE` segment.
- [ ] `nix/hosts/carters-macbook-pro/default.nix`: lift the kubelogin 0.1.9 pin when a newer release keeps the Ethos device-code token instead of prompting on every run; upstream still recommends 0.1.9 for legacy `spn:` logins.
- [ ] `ATTIC_TOKEN` in the `binary-cache` GitHub Environment expires 90 days after it is minted, and nothing reminds you; on expiry every cache push fails and `release` freezes. Rotate it before then ([docs/binary-cache.md, rotate the CI token](docs/binary-cache.md#rotate-the-ci-token)). Remove this item once something rotates it or reminds you automatically.
- [ ] `nix/hosts/scylla/desktop.nix`: scylla's HDMI-A-1 is forced on with the Steam Deck TV's EDID (`sony-tv.edid`) as Sunshine's HDR stream output, so nothing may be plugged into that port. Remove it, with `sunshine-display`'s use of it, once streams no longer need HDR or a real or dummy display takes over.
- [ ] `GITHUB_DISPATCH_TOKEN` (eltoro starts the Jellyfin outside check with it) expires on 2027-11-28; then `jellyfin-outside.service` fails and the `eltoro units` check alerts. Replace it before then ([docs/monitoring.md](docs/monitoring.md#alerts-healthchecksio)). Remove this item once GitHub runs schedules on time or the token needs no expiry.
- [ ] `flake.nix`: the `hermes-agent` input is held at a fixed rev. Before bumping it, check that upstream's newer packaging no longer reports version `0.0.0`; then edit the rev and run `nix flake update hermes-agent`.
- [ ] `nix/packages/hex.nix`: remove the PipeWire client override (`module.rt = false`) once PipeWire's client `module-rt` stops setting a zero `RLIMIT_RTTIME`; with the stock config the kernel kills Hex (`status=9/KILL`) as soon as it records or plays a sound.
- [ ] `opencode/idle-compaction/`: revisit background summary preparation when OpenCode's plugin API can prepare and hold a summary without applying it; leave the global `experimental.background_compaction` flag unchanged.
- [ ] `nix/hosts/prostagma/default.nix`: Immich is temporarily bound to `0.0.0.0` and allowed through the firewall on `immichPort` for LAN access from the Mac; revert both (and this item) once the Mac is back on the tailnet, since Tailscale Serve should stay the sole ingress.
- [ ] `nix/hosts/prostagma/media-apps.nix`: `prowlarr` and `flaresolverr` pin DNS to `1.1.1.1`/`1.0.0.1` because the LAN's DHCP hands out Cloudflare for Families (`1.1.1.3`/`1.0.0.3`), which answers their domains (`1337x.to`, `eztvx.to`, `rutracker.org`) with `0.0.0.0`; the host and every other container keep the filtered resolver. Drop the pin if the LAN's filter no longer null-routes them.

- [ ] `nix/modules/home/agent-skills.nix`: remove `home.activation.agentSkillsMigration` once the Mac has run `./install` with the module (scylla has, 2026-12-03), which removes the old skill-sync script's links from `~/.claude/skills`.
- [ ] `infra/raspberrypi/versions.tf`: `labbs/linux` is a young, single-maintainer provider (227 downloads when adopted); re-read its changelog and diff a plan against the Pi before every bump, and move to a maintained provider once one imports files, packages and system units. Remove this item when the provider is no longer a risk.

## Follow-up work

- [ ] scylla: run `./install`, then quit every Ghostty window so it restarts on the `epoll` backend (`nix/modules/home/workstation.nix`); afterwards idle `/proc/pressure/io` should be near 0 and T3 Code should stop calling scylla overloaded.

- [ ] The Mac's Claude Code gets neither `agents/AGENTS.md` nor the guard hook: only `nix/hosts/scylla/home.nix` manages `~/.claude`; move `claudeSettings` and the `CLAUDE.md` link into a module both workstations import, if Claude Code is used there.
- [ ] Run `./install` on scylla and the Mac to activate the agent guard hook (Claude Code, Copilot and the OpenCode `agent-guard` plugin), `autoMemoryEnabled = false` and the pruned `agents/AGENTS.md`; then delete the Claude auto-memory files in `~/.claude/projects/*/memory/` after moving anything durable into AGENTS.md.
- [ ] Mac: agents get MCP servers only from T3 Code now; add `fff` and browse to the Mac environment's T3 MCP settings, delete any left in its `~/.claude.json` and `~/.config/opencode/opencode.json`, and run `fnox remove --global CONTEXT7_API_KEY` there.
- [ ] Mac `~/.copilot/mcp-config.json`: finish local MCP OAuth sign-in in Copilot and verify header-authenticated work servers from a fnox-activated shell.
- [ ] Roll out the fleet: follow [docs/rollout.md](docs/rollout.md).
- [ ] prostagma: find out why the Beszel agent does not report the Intel GPU, which `nix/hosts/prostagma/beszel.nix` configures from sysfs; the cause is unknown ("What each agent collects" in [docs/monitoring.md](docs/monitoring.md#what-each-agent-collects)).
- [ ] Move scylla's `truenas-smb` credential into fnox and back up scylla's SSH host keys as admin-only records; both need `sudo` on scylla ("Still outside fnox" in `docs/secrets.md`).
- [ ] eltoro: close DNS exfiltration. `hermes` can send any name to the local resolver and MagicDNS, which forward it upstream as another user; this needs a filtering resolver.
- [ ] eltoro: stop the `hermes` CLI from being a way to run code as root. Run as root with `HERMES_HOME` at the service home, it reads configuration `hermes` can write; until then admins use `runuser --pty -u hermes -- hermes …`.
- [ ] Re-enable idle-compaction in `opencode/opencode.jsonc`: restore the chosen timers (54 minutes for configured GPT-5.6+ models, 3 for Claude, a 200k-token default with per-model overrides), set `options.logLevel` to `debug` while validating, and confirm a real Copilot session emits `session.compaction.ended` after admission and its summary request reports cache reads; then remove the log override.
- [ ] Sign `rbw` in to Bitwarden on the Mac (scylla is done): `./install`, then email, `rbw register`, `rbw login` ([docs/bitwarden.md](docs/bitwarden.md#set-up-a-workstation)).
- [ ] Deploy the Rex personal servers (scylla with `./install`, prostagma and eltoro by their auto-upgrades once merged), then check each and add it as a remote host on the Mac, with `/run/current-system/sw/bin/fish` as scylla's startup command ([docs/rex.md](docs/rex.md#linux-servers)).
- [ ] prostagma: report a Postgres collation mismatch before it breaks a deploy, for example in `./drift`. After a glibc bump the next new database fails `postgresql-setup` and takes Immich down ([docs/binary-cache.md](docs/binary-cache.md#postgres-refuses-to-create-the-database)); the VM tests start from a fresh cluster and cannot see it.
- [ ] `nix/hosts/prostagma/default.nix`: correct the `tailscale-services` comment that says the unit fails until `svc:beszel` is approved; it succeeds. The comment is inside the unit's script, so the edit restarts the unit; make it with the next change to that file.
- [ ] TrueNAS: delete the `@pre-builtin-users-read` snapshots of `reservoir/media` and `reservoir/users` (13) and `reservoir/users@pre-apps-users-drop`, all taken 2026-11-24 before ACL rewrites, once nothing has turned up missing access, say after 2026-12-08; the rewrite of `users/` also left a restore file in carter's `~/.local/state/acl-backups` on TrueNAS.
- [ ] Home Assistant: switch its TrueNAS integration to the key in `HOME_ASSISTANT_TRUENAS_API_KEY` (read-only, owned by `homeassistant`), then revoke carter's `home-assistant` key (id 2) once the audit log shows `home-assistant-readonly` logging in from `192.168.6.110`.
- [ ] Home Assistant: fix its nightly backups to TrueNAS; the newest backup in `users/homeassistant` is from 2025-10-13.
- [ ] TrueNAS: rotate the credentials a verification subagent printed into a session transcript on 2026-11-24: the Gmail OAuth client secret and refresh token (mail), the UPS monitor password, the SSH host keys and the `truenas_default` certificate's key.
- [ ] Backrest: add the `immich` plan, run its first backup and test a restore (stage 11 in [docs/rollout.md](docs/rollout.md)); nothing has copied the Immich library off-site yet.
- [ ] Backrest: move `basic-plan`'s start hook script out of `users/carter/.local/bin`; anything that can write carter's home runs code as Backrest, which reads every home.
- [ ] Backrest: notify on a failed backup or check; neither plan has an error hook, so a failure shows only in its web interface.
- [ ] Proxmox: back up VM 101 with `vzdump` into TrueNAS's `users/proxmox/dump`, which Backrest copies off-site; its disk `users/proxmox/images/101/vm-101-disk-0.qcow2` is excluded from Backrest because a running disk copied as a file is not consistent.
- [ ] prostagma: 1337x fails separately from the DNS block: Prowlarr logged Cloudflare challenge timeouts and FlareSolverr HTTP 500s from at least 2026-11-18, before the resolver changed. After the indexer DNS pin lands, check the Cardigann definition and whether FlareSolverr can solve its current challenge.
- [ ] prostagma: move Jellyfin, which the internet reaches, out of the privileged LXC (an unprivileged container or a VM); root in prostagma is root on the Proxmox host ([docs/jellyfin.md](docs/jellyfin.md#what-it-does-not-cover)).
- [ ] prostagma: Sonarr, Radarr and Prowlarr have no login of their own on their loopback ports, and qBittorrent trusts the Docker gateway, so any local user but Jellyfin reaches them; allow only Caddy, as the Backrest rule in `media-apps.nix` does.
- [ ] `./drift`: report Jellyfin accounts that drift from [docs/jellyfin.md](docs/jellyfin.md#accounts): an admin allowed remote connections, a user shown on the login screen, or family allowed deletion or subtitle management.
- [ ] prostagma: retire Plex once family use Jellyfin: drop `services.plex` (its `openFirewall` opens 32400 to the LAN) and its homepage link, move Home Assistant and Music Assistant to their Jellyfin integrations, and remove the eero forward of 32401.
- [ ] `nix/hosts/prostagma/default.nix`: make `tailscale-services` wait for tailscaled to be up. It runs `tailscale serve reset` first, so when a switch restarts tailscaled under it (2026-11-28) it fails with `netMap is nil` and leaves every Service route removed until restarted by hand.
- [x] Raspberry Pi: from the main checkout on scylla, run `infra/raspberrypi/tofu apply` to import the 12 existing resources, then `plan` must say `No changes`; applied 2026-12-07 (12 imported, no changes).
- [ ] Raspberry Pi: `Epson_ET_2988` and `/etc/cups/printers.conf` stay manual because `harryvince/cups` is a proof of concept that warns against active queues and cannot manage sharing; `infra/raspberrypi/checks.tf` asserts the queue and its sharing, port 631 and `IdleExitTimeout`. Adopt the queue if that provider matures.
- [ ] Raspberry Pi: `caddy` on 80 and `copyparty` on 3923 are carter's `systemctl --user` units, which `linux_systemd_unit` cannot drive; manage them if the provider gains user scope, or move them to system units with an explicit user.
- [ ] Raspberry Pi: decide whether `picoclaw-gateway.service` should run; it is installed but disabled and inactive (2026-12-07), so `infra/raspberrypi/services.tf` leaves it alone rather than starting or stopping it.
- [ ] Raspberry Pi: `/home/carter/vault` and the `ob` CLI remain after removing `obsidian-sync`; delete them once nothing needs them.

## Awaiting a decision

- [ ] Delete the Jellyfin core dump `river-rapid/vm-data/jellyfin/core.1535584` on TrueNAS? It is 1.5 GB, from a crash on 2026-11-24, and nothing reads it.
- [ ] Delete `river-rapid/vm-data/immich/pgData` on TrueNAS? It is 363 MB of Postgres data from an older Immich install (2025-12-19), which nothing mounts.
- [ ] Rewrite the remaining tailnet addresses out of history? PR #7 removed them from the tree, but older commits still hold several, among them the TrueNAS mount's in scylla's host files; the KDE rewrite left them (its runbook: `git show d44a958:docs/history-rewrite.md`).
- [ ] Keep or delete Handy's history and recordings (`~/.local/share/com.pais.handy` on scylla, `~/Library/Application Support/com.pais.handy` on the Mac)? Nothing removes them.
- [ ] Give each prostagma secret unit only its own store entry, so that a change to `secrets/fnox.toml` no longer restarts every secret unit and the services that require them?
- [ ] Put a read-only Docker socket proxy in front of prostagma's Beszel agent, whose Docker access is equivalent to root ("What each agent collects" in `docs/monitoring.md`)?
- [ ] Bind `opencode2` to loopback on the workstations (`--hostname 0.0.0.0` in `nix/modules/home/agent-daemons.nix`) and reach it only through Tailscale Serve? Today the LAN reaches it behind a pairing password on Scylla, whose firewall is off and which holds the keys to both servers; clients would then always need Tailscale.
- [ ] Remove eltoro's `hermes-settings-repair` timer and its test? It is a root process in the agent's directory every minute, repairing only what running `hermes` as root breaks, which the docs forbid; without it such a slip stays broken until fixed by hand.
- [ ] Pin the `copyparty` input to release tags? It tracks upstream's default branch, so a nightly can bring unreleased code to a service the internet reaches through the Cloudflare tunnel; pinning means waiting for releases and moving the tag by hand.
- [ ] Advance `release` with a credential only `main`'s runs hold (a deploy key or GitHub App in the `binary-cache` Environment), as the bypass of a ruleset on `release`? Today anything that can push can fast-forward it ([docs/ci.md](docs/ci.md#what-you-set-up-once)); untested whether a ruleset takes either as a bypass actor, and it adds a secret to rotate.
- [ ] What backs up prostagma's `/srv/apps`, and how is that copy protected? It holds the binary cache's signing key, the Beszel hub's key and every agent token, and the runbooks only assume something backs it up.
- [ ] Protect `main` with a branch rule? Nothing reviews a push to it, and GitHub takes no GitHub Actions bypass on a personal repository, so Nightly would need another credential to push ([docs/ci.md](docs/ci.md#trust-roots)).
- [ ] Change the short account passwords? Only those a person chose need it ([docs/secrets.md](docs/secrets.md#what-the-public-repository-reveals)).
