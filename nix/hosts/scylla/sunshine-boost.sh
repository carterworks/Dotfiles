# Neither step is worth refusing a stream over, so failures are only logged.
set +e -uo pipefail

# Gives a streaming session the CPU: the performance power profile, and
# Vicinae's file indexer paused (it reached 80% of a core during stream
# tests). Only the indexer stops; the launcher keeps answering.

readonly indexer='/vicinae-file-indexer( |$)'
state_dir=${XDG_STATE_HOME:-$HOME/.local/state}/sunshine-boost
saved=$state_dir/power-profile

log() {
  printf 'sunshine-boost: %s\n' "$*" >&2
}

start() {
  mkdir -p "$state_dir"
  if [ ! -s "$saved" ]; then
    powerprofilesctl get >"$saved" || log "cannot read the power profile"
  fi
  powerprofilesctl set performance || log "cannot set the performance profile"
  pkill -STOP -f "$indexer" || log "no Vicinae file indexer to pause"
}

stop() {
  pkill -CONT -f "$indexer"
  if [ -s "$saved" ]; then
    if powerprofilesctl set "$(cat "$saved")"; then
      rm -f "$saved"
    else
      log "cannot restore the power profile"
    fi
  fi
}

case ${1:-} in
  start) start ;;
  stop) stop ;;
  *)
    echo "Usage: sunshine-boost start|stop" >&2
    exit 2
    ;;
esac
exit 0
