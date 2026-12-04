# Jellyfin

Jellyfin runs on prostagma (`nix/hosts/prostagma/jellyfin.nix`). It has two
ways in, and both end at `127.0.0.1:8096`:

| From | Address | Path |
| --- | --- | --- |
| The tailnet | `https://jellyfin.<tailnet>.ts.net` | Tailscale Serve (`svc:jellyfin`) |
| The internet, for family, from the US | `https://jellyfin.cartermcbri.de` | The router forwards TCP 443 to prostagma's LAN address, where Caddy terminates TLS |

Port 8096 itself stays closed at the firewall, except to the Docker network,
from which Bazarr asks for rescans.

## What protects it

Jellyfin publishes several serious advisories a year, some of them reachable
without logging in, so the setup assumes it will one day be compromised and
limits what that gets an attacker: US-only firewall, DNS-issued wildcard
certificate, a sandboxed unit with an egress chain, admins only from home and
fail2ban. `nix/hosts/prostagma/jellyfin.nix` holds each layer and explains it;
`nix/tests/jellyfin-public.nix` and `nix/tests/jellyfin-outside.nix` test them.

The A record is DNS only, not proxied: Cloudflare's free plan forbids
proxying video, which is also why Jellyfin does not go through the tunnel that
serves `files.cartermcbri.de`. The token (`CLOUDFLARE_DNS_API_TOKEN` in fnox)
can read and edit only this zone's DNS, but a Cloudflare token cannot be
limited to one record, so if prostagma were compromised, every record in the
zone could be repointed.

### What it does not cover

- prostagma is a privileged LXC container, so root inside it is root on the
  Proxmox host. The sandbox makes getting to root harder but cannot change
  that (TODO.md).
- The address in DNS is the home address.
- `jellyfin` is an easy name to guess, and a scanner that guesses it, or
  reads it from a DNS lookup someone logged, finds the site. Expect some
  probing in the access log.
- The wildcard's key would serve any name in the zone. A compromise of
  prostagma already gives the Cloudflare token, which can get such a
  certificate anyway.

Settings in the dashboard that `jellyfin.nix` rewrites (networking, library
saving, per-user audio) last only until the next restart. **A new library**
needs its folder added to `libraryDirs` in `jellyfin.nix` first.

## Accounts

Per-user settings live in Jellyfin's database, not here. Set them in
Dashboard → Users.

**Every admin account** (yours included):

- Turn off **Allow remote connections to this server**.
- Turn on **Hide this user from login screens**.

**Each family member** gets their own account:

- **Password:** a long generated one, for example from
  `nix run nixpkgs#openssl -- rand -base64 18`, sent to them privately. On a
  TV, signing in with **Quick Connect** saves typing it: sign in on a phone,
  then approve the code the TV shows.
- **Hide this user from login screens:** on. From outside the LAN,
  `https://jellyfin.cartermcbri.de/Users/Public` should then show `[]`.
- **Allow media deletion:** off.
- **Allow subtitle management:** off.
- **Allow Live TV recording management:** off.
- **Allow remote control of other users:** off.
- **Failed login attempts before user is locked out:** `-1`. Jellyfin's default
  lets anyone who guesses a username lock that account. fail2ban and the long
  password stop guessing instead.

Leave anything else at its default unless someone needs it.

### Apps

- **Roku, Android TV and Fire TV:** the official Jellyfin app.
- **iPhone, iPad and Apple TV:** Swiftfin or Infuse.
- **Android phones:** Jellyfin for Android.
- **Vizio and other TVs with Chromecast built in:** cast from the Jellyfin
  phone app.
- **A browser:** `https://jellyfin.cartermcbri.de`.

The server address in every app is `https://jellyfin.cartermcbri.de`, with no
port.

## When it fails

- **No certificate:** see
  `journalctl -u acme-order-renew-cartermcbri.de`. It retries on its
  own; after a fix, `sudo systemctl start acme-order-renew-cartermcbri.de`
  retries at once. Until the first certificate arrives, Caddy serves a
  self-signed stand-in that every client refuses.
- **Nobody outside the LAN can connect:** `sudo ipset list -t
  jellyfin-countries` should show about 150,000 entries. If it shows none, see
  `journalctl -u jellyfin-countries`, then `sudo systemctl start
  jellyfin-countries`. A failed refresh keeps the last good list, and the unit
  fails only when it has no list or the list is over 60 days old.
- **Family abroad cannot connect:** by design. They can use the tailnet.
- **Wrong or missing A record:** see `journalctl -u cloudflare-dyndns`. A
  `403` means the token is wrong or lacks DNS edit rights on the zone.
- **Someone is banned:** `sudo fail2ban-client set jellyfin unbanip <address>`.
  Addresses on the LAN and the tailnet are never banned.
- **Jellyfin does not start after a library change:** a library folder that is
  missing from `libraryDirs`, or one that does not exist on the NAS, fails the
  unit's mounts. `journalctl -u jellyfin -b` names the path.
