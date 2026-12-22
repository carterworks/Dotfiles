# TODO

Only what would hurt if forgotten, and that nothing else reports. Older items: `git show c6dae86:TODO.md`.

- [ ] Back up the photos off-site: add Backrest's `immich` plan and test a restore (`git show c6dae86:docs/truenas.md`).
- [ ] Back up prostagma's `/srv/apps`: the cache's signing key and database and Beszel's keys have no known copy.
- [ ] Backrest does not notify on a failed backup, and `basic-plan`'s hook script sits in carter's writable home.
- [ ] Proxmox VM 101 has no backup: Backrest skips its disk, so `vzdump` it into `users/proxmox/dump`.
- [ ] Home Assistant's backups to TrueNAS stopped on 2025-10-13.
- [ ] Rotate what leaked into transcripts: TrueNAS's Gmail OAuth, UPS password, SSH host keys and `truenas_default` key; scylla's `gh` token.
- [ ] Rotate values whose classic ciphertext is public, once hosts have post-quantum keys; prostagma still holds the classic admin key.
- [ ] Review which tokens and agents can push here: whoever can is root on the servers.
- [ ] Move Jellyfin, which faces the internet, out of the privileged LXC.
- [ ] Let only Caddy reach Sonarr, Radarr, Prowlarr and qBittorrent on prostagma's loopback, as for Backrest.
- [ ] `opencode2` listens on the LAN on scylla, behind only a pairing password; bind it to loopback and use Tailscale Serve.
- [ ] eltoro: `hermes` can exfiltrate through DNS, and the `hermes` CLI run as root trusts files `hermes` can write.
- [ ] `tailscale-services` can leave every route removed when tailscaled restarts under it.
- [ ] Mac: re-encrypt its personal store to the post-quantum key, and close Immich's LAN port once it is back on the tailnet.
