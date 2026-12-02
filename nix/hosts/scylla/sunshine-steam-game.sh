set -euo pipefail

# Runs a Steam game for Sunshine and lasts as long as the game does, so the
# stream ends when the game exits and Moonlight's Quit closes the game.

[ $# -eq 1 ] || { echo "Usage: sunshine-steam-game <appid>" >&2; exit 2; }
appid=$1
class=steam_app_$appid

log() {
  printf 'sunshine-steam-game: %s\n' "$*" >&2
}

# Steam's reaper is not an ancestor of the game: a Proton game runs in a
# runtime container that outlives it. Every process of the game, and none of
# Steam's own, carries SteamAppId.
game_pids() {
  local dir
  for dir in /proc/[0-9]*; do
    if grep -qz "^SteamAppId=$appid\$" "$dir/environ" 2>/dev/null; then
      echo "${dir#/proc/}"
    fi
  done
}

running() {
  [ -n "$(game_pids)" ]
}

hypr() {
  timeout --kill-after=1s 5s hyprctl "$@"
}

# Proton games open windowed as often as not; the stream output shows only
# the game, so make it fullscreen once its window appears.
fullscreen() {
  hypr -j clients | jq -e --arg class "$class" 'any(.[]; .class == $class)' >/dev/null || return 1
  hypr eval "hl.dispatch(hl.dsp.window.fullscreen({ action = \"set\", window = \"class:^$class\$\" }))" >/dev/null
}

quit() {
  log "quitting $appid"
  # shellcheck disable=SC2046
  kill -TERM $(game_pids) 2>/dev/null || true
  for _ in $(seq 15); do
    running || exit 0
    sleep 1
  done
  log "$appid ignored TERM; killing it"
  # shellcheck disable=SC2046
  kill -KILL $(game_pids) 2>/dev/null || true
  exit 0
}

trap quit TERM INT
# Started outside Sunshine's cgroup: when Steam is not running this command
# becomes Steam, which must outlive the stream and Sunshine restarts.
uwsm app -t service -- steam "steam://rungameid/$appid"
# Updates and shader pre-caching can hold the game back for minutes.
for _ in $(seq 600); do
  running && break
  sleep 1
done
running || { log "$appid did not start within 10 minutes"; exit 1; }
# Steam runs a game's install script just before the game, so the game counts
# as gone only after a few seconds without a process.
window_wait=60
absent=0
while [ "$absent" -lt 5 ]; do
  if running; then
    absent=0
  else
    absent=$((absent + 1))
  fi
  if [ "$window_wait" -gt 0 ]; then
    window_wait=$((window_wait - 1))
    if fullscreen; then
      window_wait=0
    fi
  fi
  sleep 1
done
