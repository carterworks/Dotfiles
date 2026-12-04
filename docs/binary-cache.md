# Binary cache

Prostagma runs [Attic](https://github.com/zhaofengli/attic) as a private Nix
binary cache for the Linux hosts. It holds only what the public caches lack:
`attic push` skips any path signed by an upstream cache's key, and anything not
fetched for 14 days is garbage-collected.

The server is `nix/hosts/prostagma/binary-cache.nix`, the client on the NixOS
hosts `nix/modules/nixos/binary-cache.nix`, and the VM test
`nix/tests/binary-cache.nix`. The cache is
`http://prostagma.dropbear-tortoise.ts.net:8199/fleet`, reachable from the
tailnet only. It is an Attic "public" cache, so tailnet clients pull without a
token; pushing needs one. Nix checks every path against the cache's signing
key, so plain HTTP is fine inside the tailnet.

## What is sensitive

- **Token signing secret**: `/var/lib/secrets/attic/environment` on
  prostagma. Whoever reads it can mint any token, a push token included. Revoke
  with step 3.
- **Cache signing key**: in the `atticd` Postgres database under
  `/srv/apps/postgresql`, so also in any backup or snapshot of `/srv/apps`.
  Whoever has it can sign paths every Linux host trusts. Replace it with step 6.
- **Push token and tailnet credentials**: the `binary-cache` GitHub Environment
  (steps 3 and 4). The Attic client also keeps the last token it logged in with
  in `~/.config/attic/config.toml`; the admin tokens here expire in an hour.
- **Cache contents**: the cache is public to the tailnet, so any device the
  tailnet policy lets reach `prostagma:8199` can read every path in it.

Steps marked **You** need your accounts or a deploy, so only you can do them.
Run the rest wherever the step says.

## 0. GitHub Environment, before merging the CI workflows (**You**)

GitHub's branch rule on this Environment is the only thing that keeps the
secrets of steps 3 and 4 from a workflow edited on another branch. A job that
names a missing Environment creates it, empty and without a rule, so create it
before `.github/workflows/fleet.yml` reaches `main`.

In the repository's **Settings → Environments**, select **New environment**,
name it `binary-cache` and **Configure environment**. Under **Deployment
branches and tags**, choose **Selected branches and tags**, then **Add
deployment branch or tag rule**: **Ref type** Branch, **Name pattern** `main`,
**Add rule**. Add no other rule.

Or, from a machine where `gh` is logged in:

```sh
gh api -X PUT repos/carterworks/dotfiles/environments/binary-cache \
  -F 'deployment_branch_policy[protected_branches]=false' \
  -F 'deployment_branch_policy[custom_branch_policies]=true'
gh api -X POST repos/carterworks/dotfiles/environments/binary-cache/deployment-branch-policies \
  -f name=main -f type=branch
```

Check it; the second command must print `main branch` and nothing else:

```sh
gh api repos/carterworks/dotfiles/environments/binary-cache --jq .deployment_branch_policy
gh api repos/carterworks/dotfiles/environments/binary-cache/deployment-branch-policies --jq '.branch_policies[] | .name + " " + .type'
```

Also check that no repository-level secret has the name of one of the three
Environment secrets. The workflows pass repository secrets on with
`secrets: inherit`, so a repository secret named `ATTIC_TOKEN`,
`TS_OAUTH_CLIENT_ID` or `TS_OAUTH_SECRET` would reach runs on every branch.
This must print nothing:

```sh
gh secret list --repo carterworks/dotfiles | grep -E '^(ATTIC_TOKEN|TS_OAUTH_CLIENT_ID|TS_OAUTH_SECRET)\b'
```

## 1. First deployment (**You**)

From scylla, on a checkout that contains this change:

```sh
./install prostagma
```

Check the result on prostagma:

```sh
systemctl status atticd.service atticd-secret.service atticd-size-guard.timer --no-pager
sudo stat -c '%a %U %G' /var/lib/secrets/attic/environment   # 600 root root
curl -sS http://prostagma.dropbear-tortoise.ts.net:8199/       # any HTTP reply
```

### Postgres refuses to create the database

The deploy creates the `atticd` database, and `createdb` in step 7 does the
same. Postgres refuses when a nixpkgs update has moved glibc since the cluster
was made: `postgresql-setup` fails with `template database "template1" has a
collation version mismatch`, and Immich stays down with it because both wait
for `postgresql.target`. This happened on the first deploy, 2026-11-10. Compare
what each database recorded with what the system provides:

```sh
sudo -u postgres psql -Atc "select datname, datcollversion, pg_database_collation_actual_version(oid) from pg_database"
```

For each database whose two versions differ, rebuild its indexes and only then
record the new version; refreshing without the rebuild hides an index that may
sort wrongly. Stop `immich-server` first for `immich`. `template0` has no
recorded version and needs nothing.

```sh
sudo -u postgres psql -d <db> -c 'REINDEX DATABASE <db>'
sudo -u postgres psql -d <db> -c 'ALTER DATABASE <db> REFRESH COLLATION VERSION'
sudo systemctl start postgresql-setup postgresql.target immich-server atticd
```

## 2. Create the cache and read its public key (**You**)

The cache's signing key is created with the cache and kept in its database.

On prostagma, in the dotfiles checkout (`~/.config/dotfiles`, at the commit you
deployed), open a shell with the Attic client this flake pins, so that client
and server versions match:

```sh
nix shell --inputs-from . nixpkgs#attic-client
```

Log in with a one-hour token that may only create and read the cache. The token
goes straight into `~/.config/attic/config.toml`, never onto the screen or into
shell history:

```sh
attic login prostagma http://prostagma.dropbear-tortoise.ts.net:8199 "$(sudo atticd-atticadm make-token --sub admin --validity 1h --create-cache fleet --pull fleet)"
```

Create the cache. Name the key of every upstream cache the Linux hosts
substitute from, so that pushes skip their paths. The names come from the
flake's own `trusted-public-keys` (`nixConfig` in `flake.nix`), so they cannot drift
from it:

```sh
attic cache create prostagma:fleet --public $(nix eval --json .#nixosConfigurations.prostagma.config.nix.settings.trusted-public-keys --apply 'keys: builtins.filter (name: name != "fleet") (map (key: builtins.head (builtins.split ":" key)) keys)' | jq -r 'unique[] | "--upstream-cache-key-name", .')
attic cache info prostagma:fleet
```

`attic cache info` prints a line `Public Key: fleet:…`; put it as the
`default` of `dotfiles.binaryCache.publicKey` in
`nix/modules/nixos/binary-cache.nix`, commit, and deploy every Linux host. The
same key gates `system.autoUpgrade` on the servers.

eltoro's own firewall lets the Nix daemon through, but the tailnet policy may
not. If a host cannot reach the cache, each lookup there waits about 30
seconds before falling back to the other caches. From scylla, this prints
`Store URL: …` at once if eltoro can reach it:

```sh
ssh root@eltoro nix store info --connect-timeout 5 --store http://prostagma.dropbear-tortoise.ts.net:8199/fleet
```

Check on any Linux host:

```sh
nix config show substituters      # lists the fleet URL
nix store info --store http://prostagma.dropbear-tortoise.ts.net:8199/fleet
```

## 3. Tokens (**You**)

Hosts pull without a token, so no pull token is needed.

CI needs a push token. Treat it like root on every Linux host: the cache signs
whatever is pushed with the key every host trusts, so whoever holds the token
can put any binary on scylla, prostagma and eltoro at their next rebuild. It is
valid for 90 days.

The `binary-cache` GitHub Environment must already exist (step 0). Then, from a
machine where `gh` is logged in and `ssh prostagma` works, mint the token and
store it there in one pipe, so it never reaches the screen:

```sh
ssh prostagma sudo atticd-atticadm make-token --sub github-actions --validity 90d --pull fleet --push fleet \
  | gh secret set ATTIC_TOKEN --repo carterworks/dotfiles --env binary-cache
```

`gh` reads the value from standard input and drops the trailing newline.

### Rotate the CI token

Before the 90 days are up, run the same pipe again; `gh` replaces the secret.
`gh secret list --repo carterworks/dotfiles --env binary-cache` shows when it
was last set. Attic cannot revoke a single token, so the old one stays valid
until it expires. If it may have leaked, revoke every token instead.

### Revoke every token

Attic tokens are signed JWTs with no revocation list. To revoke them all, delete
the token signing secret and restart; a new one is generated. On prostagma:

```sh
sudo rm /var/lib/secrets/attic/environment
sudo systemctl restart atticd.service
```

This also invalidates `ATTIC_TOKEN`, so CI pushes fail, and `release` stops,
until you mint a new one with the pipe at the start of this step.

## 4. CI workflow requirements

The push is in `.github/workflows/fleet.yml` and is described in
[ci.md](ci.md). A leaked push token or tailnet credential is the main risk this
cache adds (step 3), so any change to it must keep all of these. The
`actions-lock` check fails an action missing from
`.github/workflows/actions.lock`, and `repo-lint` (`nix/tests/repo-lint.py`)
fails a `pull_request_target` or `workflow_run` trigger and top-level
`permissions` that grant writes.

- **Secrets in a GitHub Environment limited to `main`.** `ATTIC_TOKEN`,
  `TS_OAUTH_CLIENT_ID` and `TS_OAUTH_SECRET` live in an Environment named
  `binary-cache`, not in repository secrets, and only the NixOS hosts' build
  jobs in a run for `main` name it. A workflow edited on another branch then
  cannot read them.
- **Only trusted triggers.** Push to the cache only in a run for `main`: a push
  to `main`, a dispatch of Fleet on `main`, or Nightly (scheduled or
  dispatched, always on `main`), which calls Fleet.
- **Minimal.** Attic is the flake-pinned client
  (`nix run --inputs-from . nixpkgs#attic-client --`). Only a job that needs
  more than `contents: read` gets more. The Nix sandbox stays on. Secret values reach only the
  Tailscale and push steps, which run after the build; the push step writes
  the token to Attic's config file with a shell builtin, so it is in no
  process's arguments. The Tailscale action puts the OAuth secret on
  `tailscale up`'s command line itself; that is outside this repository.
  The action's binary cache is off (`use-cache: "false"`): a cache hit
  installs the cached `tailscale` binaries as root unverified.
- **No repository secrets of the same names.** Every workflow call uses
  `secrets: inherit`, which hands repository secrets to every branch (step 0).
- **Tailnet access limited to `tag:ci`.** The Tailscale OAuth client may only
  create keys for `tag:ci`, and those keys are ephemeral and preauthorised, so
  each runner leaves the tailnet when its job ends. The action (v4.4.0) adds
  `ephemeral=true&preauthorized=true` to every OAuth key itself and has no
  input to change it.
- **`release` follows the cache.** `release` advances only when all three
  hosts' pushes succeeded. Missing secrets or an unreachable cache leave the
  build green, `release` where it was and the `release` job red; a push that
  fails turns the host's job red.

### Why an OAuth client and not workload identity

The pinned action can also log in with GitHub's OIDC token (`audience`), and a
Tailscale federated identity can bind that to this repository, the
`binary-cache` Environment and `refs/heads/main`, which would remove
`TS_OAUTH_SECRET` and let Tailscale itself refuse other runs. Tailscale's
documentation does not say whether federated identities are available on a
Personal tailnet, so the workflow keeps the OAuth client. Switching later
means `id-token: write` on the three host jobs only (a job of their own, apart
from the Mac and the checks), `audience` in place of `oauth-secret`, and a
federated identity with subject
`repo:carterworks/Dotfiles:environment:binary-cache`, the custom claims
`repository_id` and `ref: refs/heads/main`, the `auth_keys` scope and the tag
`tag:ci`.

Once all three secrets are set, the next Fleet run on `main` pushes and creates
`release`; nothing in the workflow changes. To start one at once:
`gh workflow run fleet.yml --repo carterworks/dotfiles --ref main`.

`attic push` pushes the whole closure of `./result` minus anything signed by an
upstream key. Paths CI downloaded keep the upstream signature, so only unfree
repacks and local builds go up.

### Tailscale policy (**You**)

In the admin console, under **Access controls**, edit the tailnet policy file.
**Edit it; never replace it.** The console saves whatever you paste as the
whole policy, and every device and connection it no longer names is cut off.
On 2026-11-11 pasting only the lines for CI dropped the rule that let
everything reach everything, along with the `tag:nas` and `tag:prostagma`
owners: TrueNAS and prostagma vanished from every other device, and SSH,
deploys and the TrueNAS mounts on scylla failed until the old rules were back.
The console's **Logs → Configuration** page keeps each saved policy, so an
earlier version can be copied back from there.

A bare `*` in `src` matches tagged nodes too, so any rule allowing `*` would
also apply to CI. Replace such a rule with one that names everything except
CI, as the first grant below does, and keep every existing tag in
`tagOwners`: a tagged device that no rule names is unreachable.

The policy as it stood after that fix, with the addresses left out; get each
with `tailscale ip -4 <host>` from any machine on the tailnet. Your existing
sections, such as `autoApprovers`, stay as they are:

```jsonc
{
  "tagOwners": {
    "tag:nas":       ["autogroup:admin"],
    "tag:prostagma": ["autogroup:admin"],
    "tag:ci":        ["autogroup:admin"],
  },
  "hosts": {
    "prostagma": "<prostagma's 100.x address>",
    "scylla":    "<scylla's 100.x address>",
    "eltoro":    "<eltoro's 100.x address>",
  },
  "grants": [
    // Everything except CI may reach everything. A bare "*" would include CI.
    {
      "src": ["autogroup:member", "autogroup:shared", "tag:nas", "tag:prostagma"],
      "dst": ["*"],
      "ip":  ["*"],
    },
    // CI runners may reach the cache port on prostagma and nothing else.
    {"src": ["tag:ci"], "dst": ["prostagma"], "ip": ["tcp:8199"]},
  ],
  "tests": [
    {
      "src": "tag:ci",
      "accept": ["prostagma:8199"],
      "deny": [
        "prostagma:22", "prostagma:443",
        "scylla:22", "eltoro:22",
        "192.168.5.252:443",
        "1.1.1.1:443",
      ],
    },
    // Fails a policy that cuts the servers off from scylla again.
    {"src": "scylla", "accept": ["prostagma:22", "eltoro:22"]},
  ],
}
```

The console rejects a policy that breaks a test, but a test checks only the
destinations it lists: here prostagma's SSH and HTTPS ports, SSH on scylla and
eltoro, TrueNAS's LAN address and one internet address for CI, and SSH from
scylla to both servers. Add an entry for any other device you care about. No
device advertises a subnet route (2026-11-11, `tailscale debug prefs | jq
.AdvertiseRoutes` prints `null` on prostagma), so the LAN entry only matters
once one does.

After any change to the policy, also read the whole policy and confirm:

- `tagOwners` still lists every tag a device carries, and some rule still
  names each tagged device as a source.
- No rule or grant has `src: "*"`.
- No rule or grant that applies to `tag:ci` reaches `*`, `autogroup:internet`
  (exit nodes), or a LAN range.
- No grant to a Tailscale Service (`svc:…`) applies to `tag:ci`. Services have
  their own addresses, which the tests above cannot see.
- No `ssh` rule applies to `tag:ci`; the tests do not cover Tailscale SSH.

Then check from scylla that nothing else was cut off:
`tailscale status | grep -E 'prostagma|truenas'` lists both, and
`ssh prostagma true` succeeds.

Then, under **Settings → OAuth clients**, create a client with the `auth_keys`
write scope and the tag `tag:ci` only, and store its ID and secret in the
Environment. `gh` prompts for each value without echoing it:

```sh
gh secret set TS_OAUTH_CLIENT_ID --repo carterworks/dotfiles --env binary-cache
gh secret set TS_OAUTH_SECRET --repo carterworks/dotfiles --env binary-cache
```

## 5. Size and retention

On prostagma:

```sh
sudo du -sh /srv/apps/attic
df -h /srv/apps
sudo -u postgres psql atticd -c "select pg_size_pretty(pg_database_size('atticd'))"
sudo -u postgres psql atticd -c "select count(*) as paths, pg_size_pretty(sum(nar_size)) as uncompressed from nar"
sudo -u postgres psql atticd -c "select pg_size_pretty(sum(file_size)) as stored from chunk"
```

A path is removed once it has been neither pushed nor fetched for the retention
period. Garbage collection runs when atticd starts and every 12 hours after.

To change the retention for every cache, edit
`garbage-collection.default-retention-period` in
`nix/hosts/prostagma/binary-cache.nix` and deploy prostagma. A
per-cache value set with `attic` overrides the default until it is reset. The
token from step 2 has expired and could not configure anyway, so log in with a
fresh one-hour token that may only configure the cache. On prostagma, in the
dotfiles checkout:

```sh
nix shell --inputs-from . nixpkgs#attic-client
attic login prostagma http://prostagma.dropbear-tortoise.ts.net:8199 "$(sudo atticd-atticadm make-token --sub admin --validity 1h --configure-cache fleet --configure-cache-retention fleet)"
attic cache configure prostagma:fleet --retention-period '7 days'
attic cache configure prostagma:fleet --reset-retention-period
```

Every `attic cache configure` without `--retention-period` also resets the
cache's retention to the default, so any configure token needs
`--configure-cache-retention` as well as `--configure-cache`.

The cache keeps the upstream key names it was created with. Whenever
`nixConfig` in `flake.nix` adds or drops a cache, update them with the same login,
from a checkout that has the change:

```sh
attic cache configure prostagma:fleet $(nix eval --json .#nixosConfigurations.prostagma.config.nix.settings.trusted-public-keys --apply 'keys: builtins.filter (name: name != "fleet") (map (key: builtins.head (builtins.split ":" key)) keys)' | jq -r 'unique[] | "--upstream-cache-key-name", .')
attic cache info prostagma:fleet
```

To collect now rather than waiting for the next run:

```sh
sudo systemctl restart atticd.service
```

To estimate how much a host adds per generation, sum the paths in its closure
that no upstream cache signed. On a machine that has built the host's system:

```sh
nix path-info -r --json --json-format 1 "$(nix build --no-link --print-out-paths .#nixosConfigurations.scylla.config.system.build.toplevel)" | jq --argjson upstream "$(nix eval --json .#nixosConfigurations.prostagma.config.nix.settings.trusted-public-keys --apply 'keys: builtins.filter (name: name != "fleet") (map (key: builtins.head (builtins.split ":" key)) keys)')" '[.[] | select(all(.signatures[]?; split(":")[0] as $name | any($upstream[]; . == $name) | not)) | .narSize] | add // 0 | . / 1073741824'
```

That is uncompressed NAR size in GiB. zstd and chunk deduplication across
versions shrink what is stored.

### Size cap

Attic has no size limit, and `/srv/apps` also holds Postgres (Immich) and
Docker. Every 5 minutes `atticd-size-guard.timer` measures `/srv/apps/attic`;
over the cap (`sizeCapGiB` in `nix/hosts/prostagma/binary-cache.nix`,
30 GiB) it stops atticd and fails. You see it in `systemctl --failed` on
prostagma, and the reason in its journal:

```sh
journalctl -u atticd-size-guard.service -n 5 --no-pager
```

While atticd is stopped, hosts fall back to other caches and CI reports the
cache unreachable, so `release` waits.
To recover (**You**), on prostagma, pick one:

- **Collect with the current retention.** Garbage collection runs when atticd
  starts, so `sudo systemctl start atticd.service`. If the cache is still over
  the cap, the guard stops it again within 5 minutes.
- **Shorten the retention**, as above, deploy prostagma, then
  `sudo systemctl start atticd.service`.
- **Raise the cap.** Check `df -h /srv/apps` first, change `sizeCapGiB`, deploy
  prostagma, then `sudo systemctl start atticd.service`.

Then clear the failed state: `sudo systemctl start atticd-size-guard.service`.

## 6. New signing key (**You**)

If the cache's signing key may have leaked (it is in the `atticd` database,
under `/srv/apps/postgresql`), give the cache a new key pair. The paths stay:
Attic signs each narinfo as it serves it, so everything is served under the new
key at once. On prostagma, in the dotfiles checkout:

```sh
nix shell --inputs-from . nixpkgs#attic-client
attic login prostagma http://prostagma.dropbear-tortoise.ts.net:8199 "$(sudo atticd-atticadm make-token --sub admin --validity 1h --configure-cache fleet --configure-cache-retention fleet --pull fleet)"
attic cache configure prostagma:fleet --regenerate-keypair
attic cache info prostagma:fleet
```

Like any `attic cache configure`, this resets a per-cache retention (step 5).
As in step 2, put the new `Public Key` in `nix/modules/nixos/binary-cache.nix`,
commit, and deploy every Linux host. Until a host is deployed it rejects the
cache's paths and falls back to other caches or to building.

Each host's Nix daemon also keeps the narinfo of every path it has looked up,
old signature included, for up to 30 days (`narinfo-cache-positive-ttl`), and
rejects those paths until the entry expires. After deploying, clear it on each
Linux host:

```sh
sudo sh -c 'rm -f /root/.cache/nix/binary-cache-v*.sqlite*' && sudo systemctl restart nix-daemon.service
```

If the token signing secret may have leaked too, also revoke every token
(step 3).

## 7. Wipe and rebuild (**You**)

Use this if the cache is ever corrupted. It deletes everything and gives the
cache a new signing key. For a leaked signing key alone, step 6 is enough. On
prostagma:

```sh
sudo systemctl stop atticd.service
sudo -u postgres dropdb atticd
sudo -u postgres createdb -O atticd atticd
sudo find /srv/apps/attic -mindepth 1 -delete
sudo systemctl start atticd.service
```

Then repeat step 2: create the cache, put its new public key in
`nix/modules/nixos/binary-cache.nix`, deploy every Linux host, and clear each host's
narinfo cache as in step 6. Until then, hosts reject the new cache's signatures
and fall back to other caches or to building. The CI token keeps working,
because tokens depend only on the signing secret, not on the database.

## Behaviour when the cache is down

Hosts keep working; the timeouts in `nix/modules/nixos/binary-cache.nix` bound
the wait. A host that looks up a path before CI has pushed it remembers the
miss for an hour (Nix's `narinfo-cache-negative-ttl`), so it may build or
download that path elsewhere during that hour. `fallback = true` trades an
error for a build: a host may start a long local build where it would otherwise
have stopped; remove it if you would rather see the error.

