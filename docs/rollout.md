# Rollout

What is left of the owner's first rollout of the fleet configuration, in order.
Pull requests #3 and #4 are merged, all four hosts are deployed from `main`,
the cache `fleet` exists, and Nightly is active on `main` (2026-11-10). CI
pushes to the cache and created `release`, and GitHub started Nightly on its
schedule for the first time (2026-11-11). The cache's public key is set, and
prostagma and eltoro upgraded themselves to `release` overnight, with nothing
built locally (2026-11-13). Each step
names what to do and links to the runbook section that has the commands. You
can stop safely at the end of any stage. **No return** marks a step that cannot
simply be undone.

## Decisions still open

1. **Backups of prostagma's `/srv/apps`.** The cache's signing key, the Beszel
   hub's key and every agent token live there. The runbooks assume "whatever
   backs up `/srv/apps`", and none says what that is or how it is protected.
2. **A branch rule on `main`.** Nothing reviews a push to `main`, and GitHub
   takes no bypass for GitHub Actions on a personal repository, so a rule
   would need Nightly to push with another credential
   ([CI, trust roots](ci.md#trust-roots)).
3. **Short account passwords.** Change them only if a person chose them
   ([Secrets](secrets.md#what-the-public-repository-reveals)).
4. **`opencode2` on the LAN.** On both workstations it listens on every
   interface (`--hostname 0.0.0.0` in `nix/modules/home/agent-daemons.nix`),
   and Scylla's firewall is off, so anything on the LAN reaches it behind only
   its pairing password, on the machine that holds the keys to both servers.
   Binding it to loopback and reaching it through Tailscale Serve, as
   [User services](user-services.md#t3-code-and-opencode) already describes,
   closes that; a client would then always need Tailscale.
5. **`hermes-settings-repair` on eltoro.** This timer is a root process working
   inside the agent's own directory every minute, and it only repairs what
   running the `hermes` CLI as root breaks, which the docs now say never to do.
   Removing it and its test takes a root process out of the agent's territory;
   a slip with the CLI as root would then stay broken until fixed by hand.
6. **`copyparty`'s input.** It tracks upstream's default branch, so any
   nightly can bring unreleased code to a service the internet reaches through
   the Cloudflare tunnel. Pinning it to release tags narrows that, at the cost
   of waiting for releases and moving the tag by hand.

## 0. Purge KDE state from the public history

Every branch on GitHub held the names of private documents that KDE wrote
into `kde/` ([History rewrite](history-rewrite.md)). Steps 1 to 6 are done
(2026-11-25): the history is rewritten and force-pushed, and the fix is PR #34.
Each step below is a step of [History rewrite, steps](history-rewrite.md#steps),
with its commands.

1. On scylla, turn the KDE links into local files (step 1). Do this before
   anything pulls, resets or re-clones `~/.config/dotfiles`, including any
   pull of `kde-minimal-config` without a rewrite; otherwise scylla loses its
   display, HDR and tiling settings.
   After it, run `./install` on scylla only from a branch that contains
   `kde-minimal-config`; any other branch links `kde/` into `~/.config` again.
2. Disable Nightly and Fleet, push nothing, and record the open pull
   requests' commit counts (step 2).
3. Disable the `release: no rewrite` ruleset (step 3). **No return** from step
   7 on: the old history is gone from GitHub's branches.
4. Stop the agent sessions on `kde-minimal-config` and the branches stacked
   on it, rebase those unpushed branches onto its current tip, rewrite a
   fresh mirror with all of them fetched into it, verify it, and set the
   stacked branches aside in a bundle (steps 4 to 6).
5. Force-push every branch, then re-enable the ruleset and both workflows
   and run Fleet on `main` (steps 7 and 8).
6. Confirm the open pull requests show the commits and diffs they had, then
   open the KDE pull request against `main` (step 9).
7. Ask GitHub Support to purge cached views and dereference the old pull
   request refs (step 10).
8. Move scylla's and the Mac's `~/.config/dotfiles` onto the rewritten
   history with `docs/history-rewrite-move-clone.sh`
   ([Other copies](history-rewrite.md#other-copies)); scylla is done.
   prostagma and eltoro need nothing: their systems from the rewritten
   `release` are the same store paths.

## 1. Push access

These matter more now: anything that can push can create or fast-forward
`release`, and the servers run what it holds
([CI, trust roots](ci.md#trust-roots)). The repository's API shows Carter as
the only collaborator, with no deploy keys and no webhooks (2026-11-10); it
cannot show the two checks below.

1. Rotate the GitHub CLI's token on scylla: revoke it on GitHub, then
   `gh auth login`. It appeared in an agent's session transcript, and older
   versions of `./install` put it on `sudo`'s command line, which Scylla's
   journal recorded.
2. Check your personal access tokens, and the credential Hermes holds, for push
   access to the repository.

## 2. scylla

1. Reboot: a new kernel has been pending since before 2026-11-10. Then confirm
   `opencode2` and `t3` are running and Obsidian Sync resumed, with scylla in
   the vault's version history ([User services](user-services.md)).
2. Confirm `./install` left no new `*.hm-backup` files and every config link
   resolves through `home-manager-files`
   ([README, config files](../README.md#config-files)). The 31 `*.hm-backup`
   files from before 2026-11-10 come from earlier Home Manager runs and can be
   deleted. Delete the links Dotbot left that Home Manager does not own:
   `~/.config/rex/init.lua` and the dangling links in `~/.local/bin`,
   `~/.config`, `~/.claude` and `~/.agents`.

## 3. Monitoring

1. In the Tailscale admin console, approve the `svc:beszel` Service if it is
   not approved yet, and grant it to you, scylla and eltoro by name
   ([Monitoring](monitoring.md#first-deployment) step 2). Until then the
   dashboard does not answer and the scylla and eltoro agents cannot reach the
   hub.
2. Confirm the dashboard lists prostagma, scylla and eltoro as `up`.
3. On eltoro, confirm `hermes` is still blocked from the hub's address while
   root reaches it ([El Toro, post-deploy checks](eltoro.md#deploying-fence-changes)).
4. Back up the hub's private key; losing it means a new key and redeploying
   every agent ([Monitoring, data and backups](monitoring.md#data-and-backups),
   decision 1).

## 4. Servers

1. prostagma: log in to Authelia, copyparty, qBittorrent, Immich and
   Audiobookshelf. In Immich, check search and faces after the reindex
   ([Binary cache, Postgres](binary-cache.md#postgres-refuses-to-create-the-database)).
2. prostagma: delete every link Dotbot left in carter's home; Home Manager owns
   none of them.
3. eltoro: confirm the agent still answers on Discord.

## 5. Binary cache and `release`

1. Put a reminder in your calendar for about 2027-01-30 to
   [rotate `ATTIC_TOKEN`](binary-cache.md#rotate-the-ci-token), which expires
   2027-02-08. After that every push fails and `release` stops moving.

## 6. The Mac

1. Confirm Rex opens from Finder ([Rex](rex.md#macos-client)).
2. Run the same link checks as on scylla (stage 2, step 2). Delete Dotbot's
   leftover KDE, Hyprland, Quickshell and Vicinae links, and Handy's speech
   models (`~/.cache/huggingface/hub/models--handy-computer--*`,
   `~/Library/Application Support/com.pais.handy/models`).
3. Confirm the managed `opencode2` owns port 49374:
   `launchctl print gui/$(id -u)/org.nix-community.home.opencode2` shows
   `state = running`.
4. Check that `vault` 2.2.1 (up from 2.0.3) still works against the work Vault
   server.
5. Pair each client with each host ([User services](user-services.md#t3-code-and-opencode)).

## 7. Remove old secrets

The old plain-text copies are gone from prostagma and eltoro, each checked by
hash against fnox first, the removed Bifrost service's keys are revoked, and
PodMaker's feed token is rotated after it stopped logging it (2026-11-11). What
remains:

1. Change the short passwords, if decision 3 says so
   ([Secrets, rotate a secret](secrets.md#rotate-a-secret)).
2. Two leftovers on prostagma are not secrets and can go any time:
   `/root/reindex`, and the unreferenced store paths, which a garbage
   collection removes.

## 8. Zsh

Terminals, Zed, Zellij, Herdr, Rex and the agent daemons start zsh instead of
Fish ([Zsh](zsh.md)). On the Mac and on scylla:

1. Run `./install`, then open a new Ghostty window: the prompt is zsh
   (`echo $ZSH_VERSION` prints a version) and Tab opens the picker.
2. Mac: confirm the agent daemons came back, as in stage 6 step 3, and now
   start through zsh: `launchctl print gui/$(id -u)/org.nix-community.home.opencode2`
   lists `zsh` under `arguments`.

## 9. TV screensaver

1. In the Tailscale admin console, approve the `svc:tv-screensaver` Service and
   grant it to `living-room-tv`. Until then the TV reaches the renderer only
   through its LAN fallback (`192.168.4.29:8790`, open to the TV's address
   alone). The app and its scripts live in the private `sony-tv-hacking`
   repository.

## 10. Agent skills

1. On scylla and the Mac, run `./install`. Activation removes the old
   skill-sync links in `~/.claude/skills`, fetches the `animations.dev` skills
   into `~/.local/state/agent-skills/animations-dev/current/`, and removes the
   legacy `animations.dev` copies from `~/.agents/skills/`
   ([Agent skills](agent-skills.md#animationsdev)).
2. Check `/skills` in Claude Code and OpenCode: each skill is listed once,
   including `mp-code-review` and the animations.dev skills. OpenCode logs
   `duplicate skill name` for any skill left in `~/.agents/skills` or
   `~/.config/opencode/skills`. On scylla, `web-animation-design` (which
   animations.dev no longer provides) may still be in `~/.agents/skills`;
   delete it if you no longer use it.

## 11. Immich off-site backup

Nothing has copied the Immich library off-site yet
([TrueNAS, Backrest and the Immich library](truenas.md#backrest-and-the-immich-library)).

1. After the deploy, confirm Backrest can read the library and the dumps. This
   prints the newest dump's name and then `readable`:

   ```bash
   sudo docker exec backrest sh -c 'd=$(ls -1 /userdata/reservoir/media/immich/backups/*.sql.gz | tail -n 1); f=$(find /userdata/reservoir/media/immich/library -type f ! -name .immich | head -n 1); echo "$d"; head -c 1 "$d" >/dev/null && head -c 1 "$f" >/dev/null && echo readable'
   ```
2. In Backrest, add the `immich` plan with the values in that section.
3. Start its first backup by hand in the morning, so that its 8 hours or so
   end before `basic-plan` runs at midnight.
4. Test it: restore one original from `library/` and the newest dump from
   `backups/` into Backrest's storage, download both, and check the dump with
   `gzip -t`.

## 12. Jellyfin for family

Jellyfin on the internet at `https://jellyfin.cartermcbri.de`
([Jellyfin](jellyfin.md)). Do steps 1 to 3 before the pull request is
merged: the nightly upgrade deploys prostagma soon after, and without the
token `cloudflare-dyndns` fails.

1. In Jellyfin's dashboard, from home or the tailnet, for every admin account:
   turn off **Allow remote connections to this server** and turn on **Hide
   this user from login screens** ([Accounts](jellyfin.md#accounts)). Do this
   before the router forward exists, so no admin login is ever open to the
   internet.
2. In Cloudflare, create an API token from the **Edit zone DNS** template,
   with **Zone Resources** limited to `cartermcbri.de`. On the pull request's
   branch, store it in fnox (hidden input), check its length, and commit
   ([Secrets, add or change a secret](secrets.md#add-or-change-a-secret)):

   ```bash
   (IFS= read -rs v; printf %s "$v") | base64 -w0 | sfnox set CLOUDFLARE_DNS_API_TOKEN -p prostagma >/dev/null
   sfnox get CLOUDFLARE_DNS_API_TOKEN | base64 -d | wc -c
   ```
3. In the eero app, forward TCP 443 to prostagma (`192.168.4.29`), port 443.
   Leave Plex's forward for now.
4. Merge, and let the nightly upgrade or a manual deploy bring prostagma up to
   date. Then, on prostagma, `journalctl -u cloudflare-dyndns` shows the
   record set, and `sudo iptables -S jellyfin-egress` lists the rules. Within
   a few minutes Caddy has a certificate; if not, run
   `sudo systemctl reload caddy` ([When it fails](jellyfin.md#when-it-fails)).
5. Make an account for each family member with the settings in
   [Accounts](jellyfin.md#accounts), and send each one the address, their
   password and the app for their TV.
6. Run the [Checks](jellyfin.md#checks), the last ones from a phone on mobile
   data. In `/var/log/caddy/access-jellyfin.log`, `client_ip` must be the
   phone's public address, not the router's: if the router rewrote it, every
   internet client would count as local.

## Confirm the end state

- From scylla, `./drift` lists scylla, prostagma and eltoro as `in sync` with
  `release`, with no `FAILED UNITS` on any line, and exits 0
  ([Server auto-upgrade, when it fails](auto-upgrade.md#when-it-fails)).
  The Mac is not checked; run `./install` there.
- The latest Nightly run is green and its summary reads "main and release are
  now `<commit>`." or "Nothing to update.", with no problems listed below it
  ([CI, when it goes red](ci.md#when-it-goes-red)).
- On prostagma and eltoro, the morning after: `systemctl --failed` is empty,
  `systemctl list-timers nixos-upgrade.timer` shows the next run, and
  `journalctl -u nixos-upgrade.service` shows a switch to `release` with
  nothing built locally.
- On every Linux host, `nix config show substituters` lists the fleet cache
  ([Binary cache, turn the client on](binary-cache.md#turn-the-client-on)).
- The Beszel dashboard lists prostagma, scylla and eltoro as `up`.
- On eltoro, the post-deploy fence checks still pass
  ([El Toro](eltoro.md#deploying-fence-changes)).
