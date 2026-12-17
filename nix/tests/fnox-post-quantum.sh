# shellcheck shell=bash
set -euo pipefail

export HOME="$TMPDIR" FNOX_CONFIG_DIR=/var/empty
tree="$TMPDIR/tree"
store="$tree/secrets/fnox.toml"
key="$TMPDIR/age.txt"
mkdir -p "$tree/secrets"

# An admin key midway through a move to post-quantum: its classic key, then a
# post-quantum one appended to the same file.
age-keygen -pq=false -o "$key" 2>/dev/null
classic=$(age-keygen -y "$key")
(echo; age-keygen) >>"$key" 2>/dev/null
pq=$(age-keygen -y "$key" | grep '^age1pq1')
export FNOX_AGE_KEY_FILE="$key"

write_store() {
  printf 'default_provider = "admin"\n\n[providers.admin]\ntype = "age"\nrecipients = ["%s"]\n\n' "$1" >"$store"
  printf '[providers.workstations]\ntype = "age"\nrecipients = ["%s"]\n' "$2" >>"$store"
}

write_store "$pq" "$classic"
printf %s post-quantum | fnox --no-daemon -c "$store" set PQ_VALUE -p admin >/dev/null
printf %s classic | fnox --no-daemon -c "$store" set CLASSIC_VALUE -p workstations >/dev/null

test "$(fnox --no-daemon -c "$store" get PQ_VALUE)" = post-quantum
test "$(fnox --no-daemon -c "$store" get CLASSIC_VALUE)" = classic
python3 -I "$SECRETS_CHECK" "$tree"

# A provider that mixes the two kinds can never be written, so the check refuses it.
ssh-keygen -q -t ed25519 -N "" -f "$TMPDIR/host"
host=$(cut -d' ' -f1,2 "$TMPDIR/host.pub")
sed -i "s|recipients = \[\"$pq\"\]|recipients = [\"$pq\", \"$host\"]|" "$store"
if python3 -I "$SECRETS_CHECK" "$tree" 2>"$TMPDIR/err"; then
  echo "secrets-encrypted accepted a provider mixing post-quantum and SSH recipients" >&2
  exit 1
fi
grep -q 'provider admin: mixes post-quantum and classic recipients' "$TMPDIR/err"
