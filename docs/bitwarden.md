# Bitwarden from the shell

Both workstations install [`rbw`](https://github.com/doy/rbw), an unofficial
Bitwarden CLI, through `nix/modules/home/rbw.nix`. You and coding agents use it
to read logins from the vault; agents follow the `bitwarden` skill
(`agents/skills/personal/bitwarden/`).

## Why rbw and not `bw`

- **The unlocked state lives in one place.** `rbw-agent` keeps the decrypted
  keys in locked memory and answers every `rbw` call from any shell. The
  official `bw` hands out a session key (`BW_SESSION`) that each shell needs,
  so sharing it with agents means writing that key to a file, and it never
  expires on its own.
- **It locks itself.** The agent forgets the keys after `lock_timeout` seconds
  without a vault read (set in `rbw.nix`). `bw` stays unlocked until something
  runs `bw lock`.
- **It is fast.** `rbw get` answers in milliseconds; `bw` starts Node and
  decrypts the vault on every call.

What `bw` has that rbw lacks: Send, organization administration and creating
attachments. None of that is needed to look up logins; run
`nix shell nixpkgs#bitwarden-cli --command bw …` if you ever do.

## Set up a workstation

Do this once on scylla and once on the Mac, after an `./install` that includes
`rbw.nix`. Every prompt below is a pinentry prompt in the terminal you run
`rbw` from, so nothing you type reaches shell history.

1. In the Bitwarden web vault, open **Settings → Security → Keys → View API
   key**, and keep the page open. bitwarden.com refuses a login from a device
   that is not registered with this key.
2. Point rbw at your account. The email stays out of the repository, which is
   public, so it is set by hand and the activation leaves it alone:

   ```sh
   rbw config set email 'you@example.com'
   # only for an EU account:
   rbw config set base_url https://vault.bitwarden.eu
   ```

3. `rbw register`: paste the API key's `client_id`, then its `client_secret`.
4. `rbw login`: enter the master password, then the two-step code if asked.
5. Check: `rbw unlocked && rbw list | wc -l` prints the number of entries.

## Unlocking

- **You:** `rbw unlock`, or any `rbw` command, which unlocks first.
- **An agent:** the `bitwarden` skill, through `rbw-unlock-file`; `rbw/` holds
  it, the pinentry wrapper that answers it, and their tests.
- **Lock now:** `rbw lock`. A reboot, or `rbw stop-agent`, also ends the agent.

The unlocked agent outlives the shell that unlocked it: once anyone unlocks it,
every `rbw` command run as your user reads the vault without asking, until it
is idle for `lock_timeout`. That includes every coding agent session, which is
the point; lock it when you step away from a session you do not trust.

## What is on disk

- `~/.cache/rbw/` (Mac: `~/Library/Caches/rbw/`): the vault as Bitwarden
  encrypts it, readable only with the master password, plus the account's API
  access and refresh tokens in plain text. The refresh token lets whoever reads
  the file fetch the encrypted vault again, not decrypt it; `rbw purge` or
  revoking sessions in the web vault ends it.
- `~/.config/rbw/config.json` (Mac: `~/Library/Application Support/rbw/`):
  email, server, `pinentry` and `lock_timeout`.
- `~/.local/share/rbw/device_id` (Mac: under `~/Library/Application
  Support/rbw/`): the device id registered in step 3.

No master password, API key or decryption key is stored anywhere.

On the Mac a changed `lockTimeout` may not reach a running agent; `rbw
stop-agent` applies it at once.
