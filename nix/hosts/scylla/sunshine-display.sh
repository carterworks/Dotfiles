set -euo pipefail

# Streams from a Hyprland headless output sized to the Moonlight client, so a
# session gets the client's exact mode whether or not a monitor is on. The
# physical monitors are disabled for the session: Sunshine captures the only
# enabled output, and games and Big Picture open there.

readonly output=SUNSHINE

usage() {
  cat >&2 <<'EOF'
Usage:
  sunshine-display start   Create the stream output at SUNSHINE_CLIENT_WIDTH x
                           SUNSHINE_CLIENT_HEIGHT @ SUNSHINE_CLIENT_FPS and
                           disable the other monitors.
  sunshine-display stop    Restore the monitors and remove the stream output.
                           Does nothing when no session is active.
EOF
  exit 2
}

log() {
  printf 'sunshine-display: %s\n' "$*" >&2
}

die() {
  log "$*"
  exit 1
}

hypr() {
  timeout --kill-after=1s 5s hyprctl "$@"
}

monitors() {
  hypr -j monitors all
}

has_output() {
  monitors | jq -e --arg name "$output" 'any(.[]; .name == $name)' >/dev/null
}

# hyprctl exits 0 when a request fails, so check its reply as well.
hypr_ok() {
  local reply
  if ! reply=$(hypr "$@"); then
    log "hyprctl $* failed"
    return 1
  fi
  if [ "$reply" != ok ]; then
    log "hyprctl $* replied: $reply"
    return 1
  fi
}

apply() {
  hypr_ok eval "$1"
}

state_dir=${XDG_STATE_HOME:-$HOME/.local/state}/sunshine-display
state=$state_dir/monitors.json

# Command substitution, unlike a loop fed by process substitution, stops the
# script when jq fails, so a damaged snapshot is never mistaken for an empty one.
snapshot() {
  jq -e 'type == "array"' "$state" >/dev/null || die "$state is not a monitor snapshot"
  jq -r "$1" "$state"
}

# Sunshine skips the undo of a prep-cmd whose do failed, so a failed start must
# put the monitors back itself.
restore_after_failed_start() {
  local status=$?
  [ "$status" -eq 0 ] && return
  # A second signal must not cut the restore short.
  trap '' HUP INT TERM
  log "start failed; restoring the monitors"
  stop
  exit "$status"
}

start() {
  local width=${SUNSHINE_CLIENT_WIDTH:?missing SUNSHINE_CLIENT_WIDTH}
  local height=${SUNSHINE_CLIENT_HEIGHT:?missing SUNSHINE_CLIENT_HEIGHT}
  local fps=${SUNSHINE_CLIENT_FPS:?missing SUNSHINE_CLIENT_FPS}

  # A start without a stop (Sunshine killed mid-session) must keep the first
  # snapshot: the monitors are already disabled, so a new one would be empty.
  if [ ! -e "$state" ]; then
    monitors | jq --arg name "$output" '
      [.[] | select(.disabled | not) | select(.name != $name and .name != "FALLBACK")
       | {name, width, height, refreshRate, x, y, scale, transform}]
    ' >"$state.tmp"
    mv "$state.tmp" "$state"
  fi
  local names name
  names=$(snapshot '.[].name')

  trap restore_after_failed_start EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM

  if ! has_output; then
    hypr_ok output create headless "$output"
  fi
  apply "hl.monitor({ output = \"$output\", disabled = false, mode = \"${width}x${height}@${fps}\", position = \"0x0\", scale = 1 })"

  while read -r name; do
    if [ -n "$name" ]; then
      apply "hl.monitor({ output = \"$name\", disabled = true })"
    fi
  done <<<"$names"

  # Sunshine starts capturing as soon as this returns, so wait for the mode.
  local _
  for _ in $(seq 50); do
    if monitors | jq -e --arg name "$output" --argjson w "$width" --argjson h "$height" --argjson fps "$fps" '
        [.[] | select(.disabled | not)] as $on
        | ($on | length) == 1 and $on[0].name == $name and $on[0].width == $w and $on[0].height == $h
          and ($on[0].refreshRate | round) == ($fps | round)
      ' >/dev/null; then
      log "streaming ${width}x${height}@${fps} on $output"
      trap - EXIT
      return
    fi
    sleep 0.1
  done
  die "$output did not become the only output at ${width}x${height}@${fps}"
}

stop() {
  # Restore every monitor before reporting a failure, so one bad output does
  # not leave the others dark.
  local failed=0
  if [ -e "$state" ]; then
    local rules rule
    rules=$(snapshot '.[] | "hl.monitor({ output = \(.name | tojson), disabled = false, mode = \("\(.width)x\(.height)@\(.refreshRate * 1000 | round / 1000)" | tojson), position = \("\(.x)x\(.y)" | tojson), scale = \(.scale), transform = \(.transform) })"')
    while read -r rule; do
      if [ -n "$rule" ]; then
        apply "$rule" || failed=1
      fi
    done <<<"$rules"
  fi

  if has_output; then
    # Hyprland cannot remove a disabled headless output.
    apply "hl.monitor({ output = \"$output\", disabled = false })" || failed=1
    hypr_ok output remove "$output" || failed=1
  fi

  [ "$failed" -eq 0 ] || die "could not restore every monitor; kept $state for a retry"
  rm -f "$state"
}

[ "$#" -eq 1 ] || usage
case "$1" in
  start | stop) ;;
  *) usage ;;
esac

mkdir -p "$state_dir"
exec 9>"$state_dir/lock"
flock -w 10 9 || die "timed out waiting for another sunshine-display"
"$1"
