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
limits what that gets an attacker.

- **Only Jellyfin answers on the internet.** The router forwards only 443.
  Caddy's only site on the LAN address is `jellyfin.cartermcbri.de`, and it
  hides `/metrics`. Every other site is bound to loopback for Serve.
- **US addresses only.** The firewall accepts 443 from the LAN and from US
  addresses, as [DB-IP](https://db-ip.com)'s free country list places them
  (CC BY 4.0). `jellyfin-countries` loads the list at boot and refreshes it
  daily. It refuses a list with fewer than a billion US addresses and keeps the
  last good one, also on disk for the next boot. Most scanners rent servers in
  US data centres, so they still get through, and family abroad do not.
- **Certificates through DNS.** Let's Encrypt checks a domain from several
  continents, which the country rule would refuse, so the certificate comes
  through a DNS record instead (`security.acme`, with the same Cloudflare
  token as the dynamic DNS). It needs no open port. It is a wildcard for
  `*.cartermcbri.de`, so Certificate Transparency logs, which scanners watch
  for new names, show the zone but not `jellyfin`.
- **A sandbox.** Jellyfin runs as `apps`, as do Plex and copyparty, and
  `apps` can write every media share, the photos and every application's
  data, and read the containers' settings in `/srv` and copyparty's passwords
  in `/run`. Its unit sees nothing of `/srv`, `/var/lib` or `/var/cache`, none
  of the other services' sockets and state in `/run` (`InaccessiblePaths`),
  no other process, and nothing of `/mnt/truenas` except its own data
  directory and, read-only, the library folders listed in `libraryDirs`.
- **No way inward.** Jellyfin and the FFmpeg it runs may open connections only
  to the internet over IPv4 and to the local DNS resolver. They cannot reach
  the LAN, the tailnet, the containers, or the loopback services that leave
  login to Caddy (the `jellyfin-egress` iptables chain, rebuilt on every
  start). That chain sees IP traffic only: a local socket that connects
  onward, such as tailscaled's, would go around it, which is why each one
  `apps` can reach is hidden from the unit. A new service with such a socket
  needs adding there.
- **Admins only from home.** Jellyfin believes the forwarded client address
  only from loopback, which is where Caddy and Serve connect from. Caddy
  replaces whatever address a client sends. Jellyfin treats the LAN and the
  tailnet as local, and every admin account has remote access switched off,
  so an admin password is useless from the internet.
- **fail2ban** bans an address for an hour, and longer for repeat offenders,
  after 5 failed or refused logins through Caddy in 10 minutes. Caddy marks
  login requests in its access log after normalising the path, so no spelling
  of the URL escapes the count, and it escapes every value a client sends, so
  the address fail2ban bans cannot be forged. Neither that log nor Caddy's
  errors in the journal keep request headers or query strings, so no access
  tokens (`caddy-logs.nix`).
- **Dynamic DNS.** `cloudflare-dyndns` keeps the A record pointed at the home
  address every 5 minutes, and the record is DNS only. Cloudflare's free plan
  forbids proxying video, which is also why Jellyfin does not go through the
  tunnel that serves `files.cartermcbri.de`. The token
  (`CLOUDFLARE_DNS_API_TOKEN` in fnox) can read and edit only this zone's DNS. A
  Cloudflare token cannot be limited to one record, though, so if prostagma
  were compromised, every record in the zone could be repointed.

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

## Settings that are put back on every start

Before each start, the unit rewrites these settings, so a change made in the
dashboard lasts only until the next restart:

- **Networking:** the known proxies (`127.0.0.1`, `::1`), the LAN networks
  (the LAN and the tailnet), and remote access on.
- **Every library:** nothing is saved next to the media (no metadata,
  artwork, subtitles, lyrics or trickplay images). The folders are read-only to
  Jellyfin, which keeps these in its own directory instead, and still reads
  the `.nfo` files already there.
- **Every user:** English audio is preferred, and **Play default audio track
  regardless of language** is off. Jellyfin has no server-wide setting for
  either, and otherwise plays whichever track a file flags as default, which
  in some files is Russian. A new account gets these at the next restart, and
  a user's own change in Settings → Playback lasts until then. Infuse chooses
  tracks with its own settings.

**A new library** needs its folder added to `libraryDirs` in `jellyfin.nix`
first. Until then Jellyfin cannot see the folder.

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
- **Hide this user from login screens:** on. The login page's public user list
  should then come back empty (see [Checks](#checks)).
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

## Checks

From prostagma:

```bash
systemctl status jellyfin caddy fail2ban cloudflare-dyndns.timer jellyfin-countries
systemctl status acme-order-renew-cartermcbri.de
sudo iptables -S jellyfin-egress
sudo ipset list -t jellyfin-countries
sudo fail2ban-client status jellyfin
sudo journalctl -u caddy | grep -i 'jellyfin.cartermcbri.de' | tail
```

From a phone on mobile data, not home Wi-Fi:

- `https://jellyfin.cartermcbri.de` loads with a valid certificate.
- `https://jellyfin.cartermcbri.de/Users/Public` shows `[]`.
- Your admin login is refused, and a family login works.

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
