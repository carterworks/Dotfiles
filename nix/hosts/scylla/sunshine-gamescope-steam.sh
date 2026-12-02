set -euo pipefail

# Streams Steam's Big Picture inside gamescope, as on the Steam Deck. Steam
# allows one instance, so the desktop Steam shuts down for the session and
# comes back afterwards.

log() {
  printf 'sunshine-gamescope-steam: %s\n' "$*" >&2
}

steam_running() {
  pgrep -x steam >/dev/null || pgrep -x steamwebhelper >/dev/null
}

wait_for_steam_exit() {
  for _ in $(seq 60); do
    steam_running || return 0
    sleep 0.5
  done
  log "Steam is still running after 30 s"
  return 1
}

run() {
  if steam_running; then
    steam -shutdown >/dev/null 2>&1 || true
    wait_for_steam_exit
  fi
  # Sunshine stops the session with TERM; let Steam shut down cleanly first.
  trap 'steam -shutdown >/dev/null 2>&1 || true' TERM INT
  local hdr=()
  if [ "${SUNSHINE_CLIENT_HDR:-false}" = true ]; then
    hdr=(--hdr-enabled)
  fi
  uwsm app -- gamescope \
    -W "${SUNSHINE_CLIENT_WIDTH:-1920}" -H "${SUNSHINE_CLIENT_HEIGHT:-1080}" \
    -r "${SUNSHINE_CLIENT_FPS:-60}" "${hdr[@]}" -f -e -- steam -gamepadui &
  local gamescope=$!
  while ! wait "$gamescope"; do
    kill -0 "$gamescope" 2>/dev/null || break
  done
}

restore() {
  wait_for_steam_exit || true
  if ! steam_running; then
    uwsm app -t service -- steam -silent
  fi
}

case ${1:-} in
  run) run ;;
  restore) restore ;;
  *)
    echo "Usage: sunshine-gamescope-steam run|restore" >&2
    exit 2
    ;;
esac
