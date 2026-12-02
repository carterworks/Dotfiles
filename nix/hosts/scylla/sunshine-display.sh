set -euo pipefail

# Streams from a connector that the kernel forces on with the TV's EDID
# (SUNSHINE_DISPLAY_OUTPUT), set to the Moonlight client's mode and, when the
# client asks for it, to HDR. The physical monitors are disabled for the
# session: Sunshine's KMS capture takes the only active display, and games and
# Big Picture open there.
#
# Between sessions the connector is lit only while no other monitor is: two
# active displays keep the GPU's memory clock at its maximum (about 23 W more
# at idle), and Sunshine checks its encoders on an active display before it
# runs a session's prep commands.

readonly output=${SUNSHINE_DISPLAY_OUTPUT:?missing SUNSHINE_DISPLAY_OUTPUT}
readonly idle_mode=1920x1080@60

usage() {
  cat >&2 <<'EOF'
Usage:
  sunshine-display start   Create the stream output at SUNSHINE_CLIENT_WIDTH x
                           SUNSHINE_CLIENT_HEIGHT @ SUNSHINE_CLIENT_FPS and
                           disable the other monitors.
  sunshine-display stop    Restore the monitors and return the stream output
                           to idle. Does nothing when no session is active.
  sunshine-display idle    Light the stream output only while no other monitor
                           is enabled. Does nothing during a session.
  sunshine-display watch   Run idle whenever Hyprland adds or removes a monitor.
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

others_enabled() {
  monitors | jq -e --arg name "$output" \
    'any(.[]; .name != $name and .name != "FALLBACK" and (.disabled | not))' >/dev/null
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
session=$state_dir/session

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

others_on() {
  jq -r --arg name "$output" '.[] | select(.disabled | not) | select(.name != $name and .name != "FALLBACK") | .name'
}

# Disables every monitor but the stream output, adding each to the snapshot so
# that stop restores it, including one switched on during the session.
disable_others() {
  local now names name
  now=$(monitors) || return 1
  names=$(others_on <<<"$now")
  while read -r name; do
    [ -n "$name" ] || continue
    if ! snapshot '.[].name' | grep -qxF "$name"; then
      jq --argjson now "$now" --arg name "$name" \
        '. + [$now[] | select(.name == $name) | {name, width, height, refreshRate, x, y, scale, transform}]' \
        "$state" >"$state.tmp"
      mv "$state.tmp" "$state"
    fi
    apply "hl.monitor({ output = \"$name\", disabled = true })" || return 1
  done <<<"$names"
}

in_session_mode() {
  local width=$1 height=$2 fps=$3 preset=$4
  monitors | jq -e --arg name "$output" --argjson w "$width" --argjson h "$height" --argjson fps "$fps" --arg preset "$preset" '
    [.[] | select(.disabled | not)] as $on
    | ($on | length) == 1 and $on[0].name == $name and $on[0].width == $w and $on[0].height == $h
      and ($on[0].refreshRate | round) == ($fps | round) and $on[0].colorManagementPreset == $preset
  ' >/dev/null
}

# Puts the stream output in the session's mode as the only enabled output and
# waits for Hyprland, which applies rules after replying, to show it: Sunshine
# starts capturing as soon as start returns.
enter() {
  local width=$1 height=$2 fps=$3 preset=$4 depth=$5
  printf '%s %s %s %s %s\n' "$width" "$height" "$fps" "$preset" "$depth" >"$session"
  apply "hl.monitor({ output = \"$output\", disabled = false, mirror = \"\", mode = \"${width}x${height}@${fps}\", position = \"0x0\", scale = 1, bitdepth = $depth, cm = \"$preset\" })" || return 1
  disable_others || return 1
  local _
  for _ in $(seq 50); do
    in_session_mode "$width" "$height" "$fps" "$preset" && return
    sleep 0.1
  done
  return 1
}

start() {
  local width=${SUNSHINE_CLIENT_WIDTH:?missing SUNSHINE_CLIENT_WIDTH}
  local height=${SUNSHINE_CLIENT_HEIGHT:?missing SUNSHINE_CLIENT_HEIGHT}
  local fps=${SUNSHINE_CLIENT_FPS:?missing SUNSHINE_CLIENT_FPS}
  local hdr=${SUNSHINE_CLIENT_HDR:-false}

  local now
  now=$(monitors) || die "cannot read Hyprland's monitors"
  if ! jq -e --arg name "$output" 'any(.[]; .name == $name)' <<<"$now" >/dev/null; then
    log "$output is not connected (the kernel should force it on with drm.edid_firmware); streaming the active monitor instead"
    return
  fi

  # A start without a stop (Sunshine killed mid-session) must keep the first
  # snapshot: the monitors are already disabled, so a new one would be empty.
  if [ ! -e "$state" ]; then
    echo '[]' >"$state.tmp"
    mv "$state.tmp" "$state"
  fi
  snapshot '.[].name' >/dev/null

  trap restore_after_failed_start EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM

  if [ "$hdr" = true ]; then
    if enter "$width" "$height" "$fps" hdr 10; then
      log "streaming ${width}x${height}@${fps} in HDR on $output"
      trap - EXIT
      return
    fi
    log "$output did not take HDR; streaming SDR"
  fi
  enter "$width" "$height" "$fps" srgb 8 || die "$output did not become the only output at ${width}x${height}@${fps}"
  log "streaming ${width}x${height}@${fps} on $output"
  trap - EXIT
}

# During a session: undo what a config reload or a monitor coming on changed.
resume() {
  local width height fps preset depth
  [ -e "$session" ] || die "$session is missing"
  read -r width height fps preset depth <"$session" || die "$session is not a session"
  in_session_mode "$width" "$height" "$fps" "$preset" && return
  log "restoring the session's outputs"
  enter "$width" "$height" "$fps" "$preset" "$depth" || die "could not restore the session's outputs"
}

# The stream output when no session is active: dark while another monitor is
# on, otherwise lit in SDR so that Sunshine finds an active display.
settle() {
  local now
  now=$(monitors) || return 1
  if [ -n "$(others_on <<<"$now")" ]; then
    if jq -e --arg name "$output" 'any(.[]; .name == $name and (.disabled | not))' <<<"$now" >/dev/null; then
      apply "hl.monitor({ output = \"$output\", disabled = true })"
    fi
  elif jq -e --arg name "$output" 'any(.[]; .name == $name)' <<<"$now" >/dev/null; then
    if ! jq -e --arg name "$output" --arg mode "$idle_mode" '
        any(.[]; .name == $name and (.disabled | not) and .colorManagementPreset == "srgb"
          and "\(.width)x\(.height)@\(.refreshRate | round)" == $mode)' <<<"$now" >/dev/null; then
      apply "hl.monitor({ output = \"$output\", disabled = false, mirror = \"\", mode = \"$idle_mode\", position = \"0x0\", scale = 1, bitdepth = 8, cm = \"srgb\" })"
    fi
  else
    log "$output is not connected; the kernel should force it on with drm.edid_firmware"
  fi
}

idle() {
  if [ -e "$state" ]; then
    resume
  else
    settle
  fi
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

  [ "$failed" -eq 0 ] || die "could not restore every monitor; kept $state for a retry"
  if [ -e "$state" ]; then
    # Hyprland applies rules after replying; settle must see the restored
    # monitors, or it lights the stream output next to them. One unplugged
    # during the session never returns.
    local names _
    names=$(snapshot '[.[].name]')
    for _ in $(seq 50); do
      monitors | jq -e --argjson names "$names" \
        'all(.[]; ((.name | IN($names[])) | not) or (.disabled | not))' >/dev/null && break
      sleep 0.1
    done
    settle || die "could not return $output to idle; kept $state for a retry"
  fi
  rm -f "$state" "$session"
}

watch() {
  local events=${XDG_RUNTIME_DIR:?}/hypr/${HYPRLAND_INSTANCE_SIGNATURE:?}/.socket2.sock
  # Connect before the first idle, so no change between the two goes unseen.
  exec 3< <(socat -u "UNIX-CONNECT:$events" -)
  "$0" idle || log "idle failed; retrying on the next monitor change"
  local line
  # Exits when Hyprland closes the socket; systemd restarts the watcher.
  while IFS= read -r line <&3; do
    case $line in
      'monitoradded>>'* | 'monitorremoved>>'* | 'configreloaded>>'*)
        "$0" idle || log "idle failed; retrying on the next change"
        ;;
    esac
  done
}

[ "$#" -eq 1 ] || usage
case "$1" in
  start | stop | idle) ;;
  watch) watch; exit ;;
  *) usage ;;
esac

mkdir -p "$state_dir"
exec 9>"$state_dir/lock"
flock -w 10 9 || die "timed out waiting for another sunshine-display"
"$1"
