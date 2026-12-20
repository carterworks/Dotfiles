# Secrets

**Rule:** secrets are managed and encrypted with fnox in this repository. No
secret is ever committed in plain text, placed by hand on a host, or written
into the Nix store. A service that needs a secret gets it through the shared
module, `nix/modules/nixos/secrets.nix`.

**Risks the owner has accepted:**

- The store, `secrets/fnox.toml`, is public. Its ciphertext stays in Git history
  forever, so whoever ever holds a key that one of its values was encrypted to
  can read that value.
- The classic admin key also exists on prostagma, so root or the admin user
  there can read every value: the hosts' from the store, and the admin-only and
  workstation ones from Git history, which holds them encrypted to the classic
  key until 2026-12-19. Re-encrypting them to the post-quantum admin key, which
  prostagma does not have, changed no value, so this lasts until each is
  changed at its source.
- The admin-only records include eltoro's agent store (its age key, its own
  fnox store, `.env` and provider logins), Backrest's off-site repository
  password and S3 keys, and both servers' SSH host keys.

## How it works

- `secrets/fnox.toml` is the store, and every value in it is age ciphertext;
  the `secrets-encrypted` flake check (`nix/tests/secrets-encrypted.py`) fails
  on anything else.
- There are two admin keys, because age refuses to encrypt to a post-quantum
  key alongside a classic key or an SSH host key, so a provider lists one kind
  only (`secrets-encrypted` fails on a mix):
  - The **post-quantum admin key** (`age1pq1…`, read by fnox 1.52.0 or newer)
    is the only recipient of `admin` and `workstations`.
  - The **classic admin key** (`age175w5…`) sits beside the host keys in every
    other provider, until the hosts have post-quantum keys of their own.

  `~/.config/fnox/age.txt` on scylla holds both. The Mac reads only post-quantum
  values, so its Keychain item (`fnox` / `age-key`) is to hold the post-quantum
  key alone; until that is done (`TODO.md`) it holds the classic one. The item
  cannot hold both: `security find-generic-password -w` prints a value with a
  newline as hex. Both are backed up in Bitwarden as the secure notes `fnox
  post-quantum admin key` and `fnox classic admin key`; `rbw get --field notes
  '<name>'` prints the key file.
- Each `[providers.*]` entry is one set of recipients. `admin` is for records
  no host reads. `prostagma` and `eltoro` are the classic admin key plus that
  host's SSH host key. `beszel-scylla` and `beszel-eltoro` add prostagma's key
  to the host's, because the Beszel hub reads every agent's token
  ([Monitoring](monitoring.md)). `workstations` is for values your own login
  reads on a workstation, such as `ANIMATIONS_DEV_TOKEN`. A host can decrypt
  only the providers that list its key, so eltoro cannot read prostagma's
  secrets and prostagma's host key cannot read eltoro's.
- `default_provider = "admin"`, because without a provider fnox stores a value
  in plain text.
- Hosts decrypt with their existing SSH host key
  (`/etc/ssh/ssh_host_ed25519_key`), which age accepts as an identity, so a
  host needs no key of its own and no bootstrap step.
- A host declares each secret it uses under `dotfiles.fnox.secrets` and points
  the service at `config.dotfiles.fnox.secrets.<KEY>.path`; the options and the
  `fnox-secret-<KEY>` unit that writes the file are in
  `nix/modules/nixos/secrets.nix`. If the value is missing or undecryptable,
  that unit fails, and only the services that require it fail with it.
  A secret that belongs to another flake's project can stay in that project's
  own fnox store, encrypted to the same provider recipients: set `file` to it.
  Copy it with `builtins.path` so the units change only when that file does,
  not on every commit to the other repository. The `secrets-encrypted` check
  covers only this tree.
- Files live on `/run`, a tmpfs, so they are never written to a filesystem on
  disk, and every boot rebuilds them from the repository. A tmpfs can be
  swapped out, though: on a host with swap, a decrypted value can reach the swap
  device.
- The directories are root-only. A service reads its file if it runs as root,
  or if systemd hands the file to it (`LoadCredential`, `BindReadOnlyPaths`,
  `--env-file`). A service that opens the path itself as another user needs one
  of those mechanisms.
- Values are stored as base64 of the original bytes, because `fnox set` trims
  piped input and cannot hold binary. Always store with `base64 -w0 | fnox set`
  and read with `fnox get | base64 -d`; the file a service sees is then byte
  for byte what was imported.
- The units embed the store file's path. Any change to `secrets/fnox.toml`,
  even to an admin-only record, restarts every secret unit on prostagma and,
  through `Requires=`, the services that use them. Once prostagma upgrades
  itself, that happens overnight (see [Server auto-upgrade](auto-upgrade.md)).
  `dry-activate` does not list those services: on 2026-11-10 Authelia,
  cloudflared, copyparty and qBittorrent restarted without being listed.

## What the public repository reveals

Without any key, a reader of the repository learns:

- every secret's name, which host reads it, and which service uses it;
- each value's approximate length (the ciphertext is the base64 of the value
  plus a fixed overhead);
- the hosts' public keys;
- from Git history, when each value changed.

Short values of 16 to 21 bytes, such as copyparty's account passwords, the
Audiobookshelf root password and the OpenSubtitles password, should be changed
to generated values if a person chose them. Their length is public, which
narrows a guess.

## Before any command

Both admin keys are in `~/.config/fnox/age.txt` on scylla. Run every command
below from the repository checkout on scylla, in a shell where you have run:

```bash
cd ~/.config/dotfiles
export FNOX_CONFIG_DIR=/var/empty FNOX_AGE_KEY_FILE="$HOME/.config/fnox/age.txt"
sfnox() { fnox --no-daemon -c ./secrets/fnox.toml "$@"; }
set -o pipefail
```

`FNOX_CONFIG_DIR=/var/empty` keeps your personal global fnox config (and its
`default_provider`) out of the repository's store. None of these variables holds
a secret.

Never run `sfnox get` or `sfnox list --values` without a pipe: always end it in
`base64 -d | sha256sum`, `base64 -d | ssh …`, or `wc -c`. `sfnox list` (without
`--values`) only shows names and truncated ciphertext. `sfnox check` does not
decrypt anything: it reports a healthy config even with a key that opens
nothing, so never use it to prove a key works.

`set -o pipefail` only makes a failed pipeline report the failure: `sfnox set`
at its end still runs and stores whatever reached it, an empty value if the
first command failed. Check a new value's length with `sfnox get KEY_NAME |
base64 -d | wc -c`.

**Hashes:** several commands below print a SHA-256 of a secret. Compare it on
screen and never paste it anywhere public. A hash of a short password can be
guessed against offline.

## Add or change a secret

Pick the provider: the host that reads it (`prostagma`), or `admin` for a record
no host reads.

From a file already on a host (piped straight through, never on screen):

```bash
ssh prostagma 'sudo cat /path/on/host' | base64 -w0 | sfnox set KEY_NAME -p prostagma >/dev/null
```

A new random value:

```bash
nix run nixpkgs#openssl -- rand -hex 32 | tr -d '\n' | base64 -w0 | sfnox set KEY_NAME -p prostagma >/dev/null
```

`openssl` is not on scylla's PATH, hence `nix run`.

A value you type (hidden input; the variable dies with the subshell, and
nothing reaches shell history):

```bash
(IFS= read -rs v; printf %s "$v") | base64 -w0 | sfnox set KEY_NAME -p prostagma >/dev/null
```

Then check it without seeing it, by comparing hashes (do not share the
output):

```bash
sfnox get KEY_NAME | base64 -d | sha256sum
ssh prostagma 'sudo sha256sum /path/on/host'
```

Declare it in the host's Nix config (see above), run `nix flake check
--no-build`, commit, and deploy. On macOS, `base64` does not wrap and has no
`-w0`; drop the flag.

## Rotate a secret

1. Create the new value at its source if it has one (a Cloudflare tunnel
   credential, an OIDC client secret registered in an app, a VPN password).
2. Store it as in [Add or change a secret](#add-or-change-a-secret), commit,
   and deploy. The secret's unit restarts, rewrites the file, and restarts the
   services that require it.
3. If the old value leaked, revoke it at its source.

### After a key leaks

Adding or removing a recipient, or re-encrypting, never hides ciphertext that
is already published. Whoever holds a leaked key can decrypt every value in the
history that was encrypted to it. The only remedy is to change the values
themselves:

- **An admin key leaked:** change every value it opens at its source. The
  classic one opens every value in the store, the admin-only and workstation
  ones from Git history, until each is changed; the post-quantum one opens the
  admin-only and workstation values. Admin-only records include each credential
  inside eltoro's agent store (log the providers out and back in, and rotate
  every API key and token in its `.env` and fnox store), the operator records,
  Backrest's repository password and S3 keys, and both servers' SSH host keys.
  Then [rotate that admin key](#rotate-an-admin-key).
- **A host's key leaked:** change every value addressed to that host (every
  secret with that host's provider), then give the host a new SSH host key and
  [enrol it again](#enrol-a-new-or-rebuilt-host).

## Enrol a new or rebuilt host

1. Read the host's public key, and confirm its fingerprint on the host's own
   console (`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`):

   ```bash
   ssh-keyscan -t ed25519 newhost
   ```

2. Add a provider for a new host, or replace the old key of a rebuilt host
   whose SSH host key changed, in `secrets/fnox.toml`. Its admin recipient is
   the classic key, which age can mix with an SSH host key:

   ```toml
   [providers.newhost]
   type = "age"
   recipients = [
       "age175w5ysy6tncyaelddud60w59hqa2s9ht7p2cezd28pgyy595jp8q2wt0aw",
       "ssh-ed25519 AAAA… root@newhost",
   ]
   ```

3. Re-encrypt that provider's existing values to the new recipients (the classic
   admin key decrypts them):

   ```bash
   sfnox reencrypt -p newhost --dry-run
   sfnox reencrypt -p newhost -f
   ```

4. Import the host's module in its `default.nix`, declare its secrets, commit,
   and deploy.

### Rebuilding a host with its old identity

The store holds admin-only backups of prostagma's and eltoro's private SSH host
keys: `<HOST>_SSH_HOST_ED25519_KEY`, `<HOST>_SSH_HOST_RSA_KEY` and
`<HOST>_SSH_HOST_MLDSA44_ED25519_KEY`. Prostagma's ed25519 key is also its fnox
identity, so restoring it lets a rebuilt prostagma read its secrets again with
no re-enrolment. Clients' `known_hosts` keep matching too.

Restore the keys onto the new container before its first deploy from this
repository (before `./install prostagma` or `./install eltoro`). Each key
goes straight from fnox into its file, 0600 root, and the public key is
re-derived on the host:

```bash
host=prostagma; HOST=PROSTAGMA   # or: host=eltoro; HOST=ELTORO (use root@eltoro below)
for kind in ed25519 rsa mldsa44_ed25519; do
  key=$(printf '%s' "${HOST}_SSH_HOST_${kind}_KEY" | tr '[:lower:]' '[:upper:]')
  sfnox get "$key" | base64 -d |
    ssh "$host" "sudo install -m 0600 -o root -g root /dev/stdin /etc/ssh/ssh_host_${kind}_key &&
      sudo sh -c 'ssh-keygen -y -f /etc/ssh/ssh_host_${kind}_key > /etc/ssh/ssh_host_${kind}_key.pub'"
done
ssh "$host" 'sudo systemctl restart sshd'
```

The fresh container answers with its template's host key until `sshd`
restarts, so the first connection may need its `known_hosts` entry removed
(`ssh-keygen -R <host>`). Afterwards `ssh-keyscan -t ed25519 <host> |
ssh-keygen -lf -` must show the fingerprint the host had before. On eltoro there
is no `sudo`, so drop it.

A rebuilt host with a fresh key instead fails every `fnox-secret-*` unit, and
only the services that require them, until it is enrolled as above.

### Restore Backrest's repository

The off-site repository's credentials are admin-only records, so losing
prostagma does not lose its backups: add the repository in Backrest's web
interface with `BACKREST_REPO_PASSWORD`, `BACKREST_AWS_ACCESS_KEY_ID` and
`BACKREST_AWS_SECRET_ACCESS_KEY`.

## Rotate an admin key

Rotate one admin key at a time, with a new key of the same kind. The old key
stays in place, and in Bitwarden, until the new one has been shown to open
everything.

1. Make the new key, put it in a file beside the admin key you keep (from its
   Bitwarden note), and record every value's hash with the **old** keys (do not
   share the output). For the post-quantum key:

   ```bash
   umask 077
   rm -f ~/.config/fnox/new-key.txt
   age-keygen -o ~/.config/fnox/new-key.txt
   { cat ~/.config/fnox/new-key.txt; rbw get --field notes 'fnox classic admin key'; } > ~/.config/fnox/age.new.txt
   new=$(age-keygen -y ~/.config/fnox/new-key.txt)
   providers="admin workstations"
   ```

   For the classic key, which must stay classic (`-pq=false`) because the host
   providers pair it with SSH host keys:

   ```bash
   umask 077
   rm -f ~/.config/fnox/new-key.txt
   age-keygen -pq=false -o ~/.config/fnox/new-key.txt
   { cat ~/.config/fnox/new-key.txt; rbw get --field notes 'fnox post-quantum admin key'; } > ~/.config/fnox/age.new.txt
   new=$(age-keygen -y ~/.config/fnox/new-key.txt)
   providers=$(sed -n 's/^\[providers\.\(.*\)\]$/\1/p' secrets/fnox.toml | grep -vx 'admin\|workstations')
   ```

   Then, for either, back up the new key at once in its own note, which step 7
   removes, and record the hashes:

   ```bash
   rbw add --secure-note 'fnox new admin key' < ~/.config/fnox/new-key.txt
   hashes() { for k in $(sfnox list | awk 'NR > 1 && $1 ~ /^[A-Z0-9_]+$/ { print $1 }'); do
     printf '%s %s\n' "$k" "$(sfnox get "$k" | base64 -d | sha256sum | cut -d' ' -f1)"; done; }
   hashes > ~/.config/fnox/hashes.old
   ```

2. **Add** the new public key (`$new`) to the `recipients` of each provider in
   `$providers`, beside the old one, and re-encrypt while the old key is the
   identity:

   ```bash
   for p in $providers; do sfnox reencrypt -p "$p" -f; done
   ```

3. Prove that the new key opens every value, by hash:

   ```bash
   FNOX_AGE_KEY_FILE="$HOME/.config/fnox/age.new.txt" hashes | diff ~/.config/fnox/hashes.old - && echo "new key opens every value"
   ```

   Stop if `diff` prints anything.
4. Remove the old public key from those providers, re-encrypt with the new key
   as the identity, and check again:

   ```bash
   export FNOX_AGE_KEY_FILE="$HOME/.config/fnox/age.new.txt"
   for p in $providers; do sfnox reencrypt -p "$p" -f; done
   hashes | diff ~/.config/fnox/hashes.old - && echo "still every value"
   ```

5. Run `nix flake check --no-build` and commit. For the classic key, deploy
   prostagma and eltoro; on each, `systemctl list-units 'fnox-secret-*' --all
   --no-legend` shows every unit succeeded and `systemctl --failed` is empty.
   No host reads the post-quantum key; the Mac stops opening `workstations`
   values until step 6 (its activation skips the animations.dev sync).
6. For the post-quantum key only, move the personal stores to the new key
   while `~/.config/fnox/age.txt` still holds the old one, which their
   `key_file` points at:

   ```bash
   pfnox() { fnox --no-daemon -c ~/.config/fnox/config.toml "$@"; }
   phashes() { for k in $(pfnox list | awk 'NR > 1 && $1 ~ /^[A-Z0-9_]+$/ { print $1 }'); do
     printf '%s %s\n' "$k" "$(pfnox get "$k" | sha256sum | cut -d' ' -f1)"; done; }
   phashes > ~/.config/fnox/phashes.old
   # replace the old public key with $new under [providers.age] in ~/.config/fnox/config.toml
   pfnox reencrypt -p age -f
   ```

   On the Mac, do the same: record `phashes`, then re-encrypt with a temporary
   key file (mode 600) holding the old key (`rbw get --field notes 'fnox
   post-quantum admin key'`) and the new one (`rbw get --field notes 'fnox new
   admin key'`) as the age provider's identity. That is its `key_file` if the
   config sets one, since `key_file` overrides `FNOX_AGE_KEY_FILE`. Replace the
   Keychain item with the new key alone, delete the temporary file, and check
   `phashes` against the earlier ones.
7. Retire the old key, and check both stores with the new file:

   ```bash
   mv ~/.config/fnox/age.new.txt ~/.config/fnox/age.txt
   export FNOX_AGE_KEY_FILE="$HOME/.config/fnox/age.txt"
   hashes | diff ~/.config/fnox/hashes.old - && echo "store opens"
   phashes | diff ~/.config/fnox/phashes.old - && echo "personal store opens"   # post-quantum key only
   ```

   Stop if `diff` prints anything. For the post-quantum key, the Mac's check in
   step 6 must have passed too. Only then replace the Bitwarden backup, which
   until now still holds the old key, and drop the extra note:

   ```bash
   rbw edit --field notes 'fnox post-quantum admin key' < ~/.config/fnox/new-key.txt   # or 'fnox classic admin key'
   rbw remove 'fnox new admin key'
   ```

   Delete `new-key.txt`, `hashes.old`, `phashes.old` and every other copy of
   the old key, including prostagma's for the classic one. It still opens the
   old ciphertext in Git history, so [change the values](#after-a-key-leaks)
   it must no longer open.

## eltoro's agent store

The agent's own fnox store stays where it is. `/var/lib/hermes/.hermes/fnox.toml`
is encrypted to the agent's key at `/var/lib/hermes/.config/fnox/age.txt`, both
owned by `hermes`, and the agent's workflow (`fnox import` after a wizard)
writes to it. Moving it here would make root write into a directory the agent
controls, which is the symlink hazard `hermes-settings-repair` guards against.
It would also make every re-import a commit.

What a rebuild would lose is backed up as **admin-only** records, so neither
host's key can read them and the agent gains nothing it cannot read today:
`ELTORO_HERMES_AGE_KEY`, `ELTORO_HERMES_FNOX_TOML`, `ELTORO_HERMES_ENV` and
`ELTORO_HERMES_AUTH_JSON` (provider logins; they refresh, so a restored copy may
need a fresh login).

Every read and write of these files runs **as `hermes`**, never as root. The
agent can replace any of its files with a symlink. Read as root, a symlink to a
root-only file would pull that file into the backup, and a later restore would
hand it to the agent. Read as `hermes`, it can only return what the agent can
already read. The backup holds whatever the agent left in those files, and
restoring it as `hermes` gives the agent nothing beyond its own.

Refresh the backup after the agent's store changes:

```bash
for pair in ELTORO_HERMES_AGE_KEY:/var/lib/hermes/.config/fnox/age.txt \
            ELTORO_HERMES_FNOX_TOML:/var/lib/hermes/.hermes/fnox.toml \
            ELTORO_HERMES_ENV:/var/lib/hermes/.hermes/.env \
            ELTORO_HERMES_AUTH_JSON:/var/lib/hermes/.hermes/auth.json; do
  ssh -n root@eltoro runuser -u hermes -- cat "${pair#*:}" | base64 -w0 | sfnox set "${pair%%:*}" -p admin >/dev/null
done
```

Restore onto a rebuilt eltoro before starting the services, again as `hermes`.
The remote command is a single-quoted `sh -c` that fish and sh read the same
way. The tmpfiles rules then set `.env` back to `root:hermes 0640`:

```bash
for pair in ELTORO_HERMES_AGE_KEY:/var/lib/hermes/.config/fnox/age.txt \
            ELTORO_HERMES_FNOX_TOML:/var/lib/hermes/.hermes/fnox.toml \
            ELTORO_HERMES_ENV:/var/lib/hermes/.hermes/.env \
            ELTORO_HERMES_AUTH_JSON:/var/lib/hermes/.hermes/auth.json; do
  sfnox get "${pair%%:*}" | base64 -d |
    ssh root@eltoro runuser -u hermes -- sh -c \
      "'umask 077; mkdir -p \"\$(dirname \"\$1\")\" && cat > \"\$1\"'" _ "${pair#*:}"
done
ssh root@eltoro 'systemd-tmpfiles --create && systemctl restart hermes-gateway hermes-dashboard'
```

## Still outside fnox

- **scylla's SMB credential**, `/etc/credstore.encrypted/truenas-smb.creds`.
  It is a systemd credential sealed to the machine, so it already lives encrypted
  and cannot be read without `sudo`. To move it into fnox, re-create it from the
  TrueNAS account on scylla, and give scylla a provider and the module.
- **scylla's SSH host keys.** They need `sudo` to read; back them up like the
  servers' (admin-only) when that is available.
- **Tailscale authentication.** By the owner's choice no auth key is stored;
  each host is logged in by hand with `sudo tailscale up`.
- **The binary cache's token-signing secret**, `/var/lib/secrets/attic/environment`.
  It is generated on the host on first start by design, and deleting it
  revokes every cache token (see
  [Binary cache](binary-cache.md#revoke-every-token)).

- **State applications generate and rewrite themselves**: databases, session
  stores, keys an app created in its own config directory, Tailscale's
  certificates. fnox cannot manage files an application rewrites; they belong
  to the application and its backups.
- **The admin's own keys and personal stores on prostagma**: the classic admin
  age key, a personal fnox config, and an admin SSH key. They are not deployment
  inputs. The age key's presence there is an accepted risk (see the top of this
  page).
- **The CI secrets** in the `binary-cache` GitHub Environment: `ATTIC_TOKEN`,
  `TS_OAUTH_CLIENT_ID` and `TS_OAUTH_SECRET`. GitHub cannot read them back, so
  they cannot be backed up; mint new ones instead (see
  [Binary cache](binary-cache.md)).
- **The owner's personal fnox store** on each workstation,
  `~/.config/fnox/config.toml`, which holds API tokens for workstation tools
  and is loaded by `fnox activate` in `nix/modules/home/workstation.nix`. It is
  encrypted with fnox to the post-quantum admin key, but lives outside this
  repository.
- **eltoro's workspace deploy key**, the write-enabled GitHub key for
  `/var/lib/hermes/workspace`. It is configured out of band (see
  [eltoro](eltoro.md#application-workspace)); if lost, add a new one on GitHub.
