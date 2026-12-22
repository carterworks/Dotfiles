# Dotfiles

One Nix flake for four machines, plus OpenTofu for two appliances.

| Host | What | Changed by |
|---|---|---|
| `scylla` | NixOS desktop | `./install` on it |
| `carters-macbook-pro` | nix-darwin laptop | `./install` on it |
| `prostagma` | NixOS LXC on Proxmox: media, photos, SSO, binary cache | itself, nightly, from `release` |
| `eltoro` | NixOS LXC on Proxmox: a fenced Hermes agent | itself, nightly, from `release` |
| `truenas`, `raspberrypi` | NAS, print server | `infra/<host>/tofu plan`, then `apply`, from scylla's main checkout only |

Push to `main`: CI builds every host, fills the binary cache on prostagma and moves `release`; the servers switch
to it at 04:30. Nightly runs `./update --apply` and does the same.

```bash
./install                     # this machine
./install prostagma           # build here, activate there; any nixos-rebuild action may follow
./update                      # what is out of date; --apply updates it, --majors allows major image versions
./status fleet                # updates, failed units, reboots, tofu drift
nix flake check               # what CI runs
```

Home Manager links config files out of `~/.config/dotfiles`, so the checkout must be there and edits apply at once.
A new file needs `git add` and `./install`. KDE files in `kde/` are merged instead; add one with `git add -f`.

The old runbooks are in history: `git show c6dae86:docs/<name>.md`, with names from `git ls-tree c6dae86 docs/`.

## Secrets

Run on scylla, in the checkout. Never let `sfnox get` print to the screen.

```bash
export FNOX_CONFIG_DIR=/var/empty FNOX_AGE_KEY_FILE="$HOME/.config/fnox/age.txt"
sfnox() { fnox --no-daemon -c ./secrets/fnox.toml "$@"; }
(IFS= read -rs v; printf %s "$v") | base64 -w0 | sfnox set KEY -p prostagma >/dev/null   # typed, unseen
sfnox get KEY | base64 -d | wc -c                                                        # check it is not empty
```

The provider (`-p`) says who can decrypt: a host, or `admin` for records no host reads. Declare the secret under
`dotfiles.fnox.secrets` and use its `.path`. Both admin keys are in Bitwarden: `fnox post-quantum admin key` and
`fnox classic admin key`. The ciphertext is public forever, so after a key leaks, change the values themselves.
Rotating a key or enrolling a host: `git show c6dae86:docs/secrets.md`.

## Rebuild a machine

- **Mac**: install Nix with the [Determinate installer](https://github.com/DeterminateSystems/nix-installer), clone,
  `./install`.
- **scylla**: install NixOS, clone, replace `nix/hosts/scylla/hardware.nix` with the output of
  `nixos-generate-config --show-hardware-config`, `./install`.
- **A server**: on Proxmox (`herodotus`), create the container, pass `/dev/net/tun` through in `/etc/pve/lxc/<id>.conf`
  for Tailscale, authorize the admin key for root, and restore its SSH host keys, which decrypt its secrets. Then
  `ELTORO_HOST=root@<address> ./install eltoro` (or `PROSTAGMA_HOST`) and `tailscale up` on it.

```bash
pct create 102 local:vztmpl/nixos-image-lxc-proxmox-26.05pre-git-x86_64-linux.tar.xz --hostname eltoro \
  --ostype nixos --unprivileged 1 --memory 3072 --swap 512 --cores 2 --rootfs local-lvm:32 --features nesting=1 \
  --net0 name=eth0,bridge=vmbr0,ip=dhcp,firewall=1 --onboot 1 --startup order=3

host=root@<address>; HOST=ELTORO   # or PROSTAGMA
for kind in ed25519 rsa mldsa44_ed25519; do
  sfnox get "${HOST}_SSH_HOST_${kind^^}_KEY" | base64 -d | ssh "$host" "umask 077
    cat > /etc/ssh/ssh_host_${kind}_key && ssh-keygen -y -f /etc/ssh/ssh_host_${kind}_key > /etc/ssh/ssh_host_${kind}_key.pub"
done
ssh "$host" systemctl restart sshd
```

eltoro also needs its Proxmox firewall back (`/etc/pve/firewall/102.fw` and `cluster.fw`: no traffic to or from the
LAN except UDP 41641 in), and the agent's own store, written as `hermes` because the agent can plant symlinks:

```bash
for pair in ELTORO_HERMES_AGE_KEY:.config/fnox/age.txt ELTORO_HERMES_FNOX_TOML:.hermes/fnox.toml \
            ELTORO_HERMES_ENV:.hermes/.env ELTORO_HERMES_AUTH_JSON:.hermes/auth.json; do
  sfnox get "${pair%%:*}" | base64 -d | ssh root@eltoro runuser -u hermes -- sh -c \
    "'umask 077; mkdir -p \"\$(dirname \"\$1\")\" && cat > \"\$1\"'" _ "/var/lib/hermes/${pair#*:}"
done
ssh root@eltoro 'systemd-tmpfiles --create && systemctl restart hermes-gateway hermes-dashboard'
```

Never run `hermes` as root: `runuser --pty -u hermes -- hermes …`.

## When something breaks

- **`release` does not move**: usually `ATTIC_TOKEN` has expired (90 days). Mint one, then
  `gh workflow run fleet.yml --ref main`:

  ```bash
  ssh prostagma sudo atticd-atticadm make-token --sub github-actions --validity 90d --pull fleet --push fleet \
    | gh secret set ATTIC_TOKEN --env binary-cache
  ```
- **A bad change reached `release`**: `sudo systemctl stop nixos-upgrade.timer` on the servers, revert on `main`, let CI
  move `release`, start the timer again. `nixos-rebuild switch --rollback` undoes a switch, but not data an app already migrated.
- **Postgres reports a collation version mismatch** (after a glibc update; takes Immich down): stop `immich-server`, run
  `REINDEX DATABASE <db>` and only then `ALTER DATABASE <db> REFRESH COLLATION VERSION` in each affected database, then
  start `postgresql-setup postgresql.target immich-server atticd`.
- **Restore a file**: Backrest's web page. Its repository's credentials are `BACKREST_*` in the store, so losing
  prostagma loses no backup. The `immich` plan and a full restore: `git show c6dae86:docs/truenas.md`.
- **OpenTofu state** lives only on scylla, encrypted. Lost, it is re-imported by the `import` blocks; read the plan
  first. To stop managing something, `tofu state rm` it *before* deleting its block, or the next apply destroys it.

## GitHub settings the workflows rely on

- The Environment `binary-cache`, limited to the branch `main`, alone holds `ATTIC_TOKEN`, `TS_OAUTH_CLIENT_ID` and
  `TS_OAUTH_SECRET`; repository secrets of those names would reach every branch. The tailnet policy lets `tag:ci`
  reach only `prostagma:8199`.
- Actions: read-only workflow token, approval for all external contributors, and a policy requiring
  `.github/workflows/actions.lock` (regenerate it with `gh actions-lock`).
- A ruleset forbids deleting or force-pushing `release`. Whoever can push here is root on the servers.
