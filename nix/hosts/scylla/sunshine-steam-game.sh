set -euo pipefail

# Runs a Steam game for Sunshine and lasts as long as the game does, so the
# stream ends when the game exits and Moonlight's Quit closes the game.

[ $# -eq 1 ] || { echo "Usage: sunshine-steam-game <appid>" >&2; exit 2; }
appid=$1
# Steam starts every game under its reaper; anchoring on it keeps the match
# off shells whose command line merely mentions the game.
pattern="^[^ ]*/reaper SteamLaunch AppId=$appid( |$)"
class=steam_app_$appid

log() {
  printf 'sunshine-steam-game: %s\n' "$*" >&2
}

running() {
  pgrep -f "$pattern" >/dev/null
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

descendants() {
  local pid
  for pid in $(pgrep -P "$1"); do
    descendants "$pid"
    echo "$pid"
  done
}

quit() {
  log "quitting $appid"
  pkill -TERM -f "$pattern" || true
  for _ in $(seq 15); do
    running || exit 0
    sleep 1
  done
  # The reaper re-parents its children, so killing it alone leaves the game.
  log "$appid ignored TERM; killing it"
  local reaper
  for reaper in $(pgrep -f "$pattern"); do
    # shellcheck disable=SC2046
    kill -KILL $(descendants "$reaper") "$reaper" 2>/dev/null || true
  done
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
# Steam runs a game's install script under the same reaper just before the
# game, so the game counts as gone only after a few seconds without one.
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
