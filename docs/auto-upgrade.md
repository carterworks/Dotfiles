# Server auto-upgrade

prostagma and eltoro switch themselves to the `release` branch every night;
`system.autoUpgrade` in `nix/modules/nixos/server.nix` holds the schedule and
why it needs the [binary cache](binary-cache.md). Scylla and the Mac never do;
run `./install` there. The switch evaluates on the host (eltoro peaks at about
0.9 GB of its 3 GB) and never reboots.

## What an unattended switch restarts

Activation restarts every unit whose unit file changed, reloads those marked
for reload, starts new units and stops removed ones, as `./install` does. The
upgrade unit itself is never restarted mid-run. What that means here:

- **prostagma**
  - A `docker-*` container restarts when its unit changes: a new image digest
    from `./update`, or a changed option or environment. If the Docker package
    changes, `docker.service` restarts, and with live restore off every
    container restarts with it.
  - Any change to `secrets/fnox.toml`, even to an admin-only record, restarts
    every `fnox-secret-*` unit and every service that requires them (see
    [Secrets](secrets.md)).
  - Caddy, Authelia, Immich, atticd and the rest restart when their package or
    configuration changes. While atticd restarts, a host upgrading at the same
    moment falls back to the public caches.
  - Restarting `tailscaled` drops the tailnet for a few seconds; a restarted
    `sshd` keeps existing sessions.
- **eltoro**
  - `hermes-gateway` and `hermes-dashboard` restart when Hermes or their units
    change, which drops open Discord sessions.
  - Egress fence changes arrive this way too. `firewall.service` is reloaded,
    not restarted, so the agent keeps running behind the catch-all while the
    chain is rebuilt. See "Deploying fence changes" in [El Toro](eltoro.md).

## When it fails

- **Fetch, evaluation or build fails**: nothing is activated. The host keeps
  running its current generation, which stays the boot default.
- **Activation fails** (a unit does not start): the new generation is already
  the system profile and the boot default. Activation carries on with the other
  units, and the host runs the new generation with those units failed. NixOS
  does not roll back by itself.

Either way `nixos-upgrade.service` fails, and the host's `units` check on
healthchecks.io alerts ([Monitoring](monitoring.md#alerts-healthchecksio)). On
the host:


```sh
systemctl --failed
journalctl -u nixos-upgrade.service -n 50 --no-pager
systemctl list-timers nixos-upgrade.timer
```

From scylla, `./status fleet` (or `./status fleet --exact --ref release`) lists
each host as `in sync` or `behind`, with when its running generation was
activated, and adds `FAILED UNITS: <n>` to the line of any host with failed
systemd units. A failed fetch or build leaves the server `behind`. A failed
activation does not: the host runs `release`, so the failed-unit count is what
shows it, and `systemctl --failed` on the host names the units. Either way
`./status fleet` exits non-zero.

To go back: `sudo nixos-rebuild switch --rollback` on the host, or fix the
problem on `main`. The next night tries again with whatever `release` then
holds.
