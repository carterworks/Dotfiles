# TODO

Details of any item: `git show c6dae86:TODO.md`, and `git show c6dae86:docs/rollout.md` for the rollout.

## Remove when the condition holds

- [ ] `ATTIC_TOKEN` expires 90 days after minting and nothing reminds you; `release` then freezes (README, "When something breaks").
- [ ] `GITHUB_DISPATCH_TOKEN` expires 2027-11-28; `jellyfin-outside.service` then fails.
- [ ] `infra/truenas/versions.tf`: drop `insecure = true` once TrueNAS serves a valid certificate for its tailnet name.
- [ ] `t3code-cli.nix`: drop `dontStrip` once patchelf keeps the Node SEA payload; check `t3 --version` and `t3 serve`.
- [ ] `carters-macbook-pro`: lift the kubelogin 0.1.9 pin once a newer release keeps the Ethos device-code token.
- [ ] `scylla/desktop.nix`: drop the forced HDMI-A-1 output once streams need no HDR or a dummy display takes over.
- [ ] `flake.nix`: before bumping `hermes-agent`, check that upstream no longer reports version `0.0.0`.
- [ ] `hex.nix`: drop the `module.rt = false` override once PipeWire stops setting a zero `RLIMIT_RTTIME`.
- [ ] `prostagma/default.nix`: Immich listens on the LAN for the Mac; close it once the Mac is back on the tailnet.
- [ ] `media-apps.nix`: drop the indexers' DNS pin if the LAN's filter stops blocking their domains.
- [ ] `agent-skills.nix`: remove `agentSkillsMigration` once the Mac has run `./install`.
- [ ] `infra/raspberrypi`: `labbs/linux` has one maintainer; read its changelog and a plan before every bump.

## Rollout left to the owner

- [ ] scylla and Mac: `./install`, then restart Ghostty; delete Claude's auto-memory files once anything durable is in AGENTS.md.
- [ ] scylla: rotate the `gh` token, which leaked into a transcript and the journal; review which tokens and agents can push.
- [ ] TrueNAS: rotate what a transcript exposed on 2026-11-24: Gmail OAuth, UPS monitor password, SSH host keys, `truenas_default` key.
- [ ] Tailscale admin console: approve `svc:beszel` and `svc:tv-screensaver`; grant them by name, not to `*`.
- [ ] Telegram on scylla: `tdl login && chmod 700 ~/.tdl`, keeping Telegram Desktop logged in.
- [ ] scylla: log in to Discord Phoenix, then decide whether it replaces `discord`.
- [ ] Mac: re-encrypt the personal store to the post-quantum key and make the Keychain item `fnox`/`age-key` hold only that.
- [ ] Mac: add `fff`, browse and `baku` to T3's MCP settings, finish Copilot's MCP sign-in, set up `rbw`, `chsh` to Nix's bash.
- [ ] Mac: manage `~/.claude` as `scylla/home.nix` does, if Claude Code is used there.
- [ ] Rex: add scylla, prostagma and eltoro as remote hosts on the Mac, with fish as scylla's startup command.
- [ ] Backrest: add the `immich` plan, run it and test a restore; nothing has copied the photos off-site yet.

## Work

- [ ] fnox 1.53 (upstream's binary): check that every `fnox-secret-*` unit succeeded on each host, and that the Mac still opens its store.
- [ ] fnox: move hosts to post-quantum identities, then rotate values whose classic ciphertext is public; prostagma still holds the classic admin key.
- [ ] fnox: take in scylla's `truenas-smb` credential and back up scylla's SSH host keys.
- [ ] eltoro: a filtering resolver, since `hermes` can exfiltrate through DNS.
- [ ] eltoro: stop the `hermes` CLI run as root from reading configuration that `hermes` can write.
- [ ] prostagma: move Jellyfin, which faces the internet, out of the privileged LXC.
- [ ] prostagma: let only Caddy reach Sonarr, Radarr, Prowlarr and qBittorrent on loopback, as for Backrest.
- [ ] prostagma: retire Plex once family use Jellyfin; also its homepage link and the router's forward of 32401.
- [ ] prostagma: `tailscale-services` must wait for tailscaled; it runs `serve reset` first and can leave every route removed.
- [ ] prostagma: 1337x still fails in Prowlarr (Cloudflare challenge timeouts); Beszel does not report the Intel GPU.
- [ ] `./status`: report Postgres collation mismatches and Jellyfin accounts that drift from the intended policy.
- [ ] Backrest: move `basic-plan`'s hook out of carter's home, and notify on a failed backup or check.
- [ ] Proxmox: back up VM 101 with `vzdump` into `users/proxmox/dump`.
- [ ] TrueNAS: delete the `@pre-builtin-users-read` and `@pre-apps-users-drop` snapshots and carter's `acl-backups`.
- [ ] Home Assistant: use `HOME_ASSISTANT_TRUENAS_API_KEY`, then revoke key 2; its backups stopped on 2025-10-13.
- [ ] Raspberry Pi: manage the CUPS queue and carter's `caddy` and `copyparty` user units once a provider can; delete `~/vault` and `ob`.

## Decisions

- [ ] Delete TrueNAS's `vm-data/jellyfin/core.1535584` (1.5 GB) and `vm-data/immich/pgData` (363 MB, old)?
- [ ] Rewrite the remaining tailnet addresses out of Git history?
- [ ] Keep Handy's history and recordings on scylla and the Mac?
- [ ] Give each prostagma secret unit only its own entry, so a store change stops restarting every service?
- [ ] Put a read-only socket proxy in front of the Beszel agent's Docker access?
- [ ] Bind `opencode2` to loopback and reach it only through Tailscale?
- [ ] Remove `hermes-settings-repair`, which repairs only what running `hermes` as root breaks?
- [ ] Pin `copyparty` to release tags?
- [ ] Protect `main`, and move `release` with a credential only `main` holds?
- [ ] What backs up prostagma's `/srv/apps` (cache signing key, Beszel keys, Postgres)?
- [ ] Change the short passwords a person chose? Their lengths are public.
- [ ] Run or remove `picoclaw-gateway.service` on the Raspberry Pi?
