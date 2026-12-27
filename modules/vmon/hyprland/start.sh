#!/usr/bin/env bash
set -euo pipefail
umask 077
source "${BASH_SOURCE[0]%/*}/sunshine-hyprland-vmon-runtime.sh"
hypr_vmon_resolve_session

NAME=$HYPR_VMON_NAME
STATE_DIR=$(hypr_vmon_runtime_state_dir)
PHYSICAL_STATE="$STATE_DIR/physical-monitors.json"
WIDTH="${SUNSHINE_CLIENT_WIDTH:-1920}"
HEIGHT="${SUNSHINE_CLIENT_HEIGHT:-1080}"
FPS="${SUNSHINE_CLIENT_FPS:-60}"
FPS="${FPS%.*}"
[[ $WIDTH =~ ^[1-9][0-9]{0,4}$ ]] && (( WIDTH <= 16384 )) || WIDTH=1920
[[ $HEIGHT =~ ^[1-9][0-9]{0,4}$ ]] && (( HEIGHT <= 16384 )) || HEIGHT=1080
[[ $FPS =~ ^[1-9][0-9]{0,3}$ ]] && (( FPS <= 1000 )) || FPS=60
RES="${WIDTH}x${HEIGHT}@${FPS}"
OWNED=0
STATE_COMMITTED=0
STATE_WRITTEN=0
STATE_TMP=""
PHYSICAL_MONITORS=""

monitor_json() {
  hyprctl monitors -j
}

monitor_exists() {
  local json
  json=$(monitor_json) || return 1
  jq -e --arg name "$NAME" 'type == "array" and any(.[]; .name == $name)' <<< "$json" >/dev/null
}

configure_monitor() {
  local result
  result=$(hyprctl eval "hl.monitor({ output = \"$NAME\", mode = \"$RES\", position = \"9999x0\", scale = 1 })" 2>/dev/null) \
      && [[ $result == ok ]]
}

cleanup_partial_start() {
  local status=$? restore_ok=1 output_ok=1
  trap - EXIT
  [[ -n $STATE_TMP ]] && rm -f -- "$STATE_TMP"
  if (( ! STATE_COMMITTED )) && [[ -f $PHYSICAL_STATE ]]; then
    if ! hypr_vmon_apply_physical_monitors restore "$PHYSICAL_STATE"; then
      restore_ok=0
      status=1
    fi
  fi
  if (( ! STATE_COMMITTED && OWNED )) && monitor_exists; then
    if ! hyprctl output remove "$NAME" >/dev/null; then
      echo "Could not remove the incomplete Hyprland headless output $NAME." >&2
      output_ok=0
      status=1
    fi
  fi
  if (( ! STATE_COMMITTED && restore_ok && output_ok )); then
    rm -f -- "$PHYSICAL_STATE"
    if (( STATE_WRITTEN )); then
      rm -f -- "$STATE_DIR/state"
    fi
  fi
  exit "$status"
}

trap cleanup_partial_start EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -p "$STATE_DIR"
chmod 700 "$STATE_DIR"
exec 9>"$STATE_DIR/lock"
flock -x 9

# Sunshine runs one app at a time, so existing state means the previous session
# ended without its undo hook (a crash). Its snapshot of the physical displays
# is still the right one to restore, so take the session over and keep it.
if [[ -f $STATE_DIR/state ]]; then
  local_state=()
  mapfile -t local_state < "$STATE_DIR/state"
  [[ ${#local_state[@]} == 2 && ${local_state[1]} == [01] ]] \
    || { echo "Invalid Hyprland virtual-monitor state." >&2; exit 1; }
  OWNED=${local_state[1]}
  STATE_WRITTEN=1
elif [[ -e $PHYSICAL_STATE ]]; then
  echo "A stale Hyprland virtual-monitor state exists; restoring it. Start again." >&2
  exit 1
elif monitor_exists; then
  echo "An unmanaged output named $NAME already exists; refusing to alter it." >&2
  exit 1
fi
if [[ ! -f $PHYSICAL_STATE ]]; then
  PHYSICAL_MONITORS=$(hypr_vmon_capture_physical_monitors "$NAME") || exit 1
fi

if ! monitor_exists; then
  if ! hyprctl output create headless "$NAME"; then
    if ! monitor_exists; then
      echo "Hyprland could not create the headless output $NAME." >&2
      exit 1
    fi
  else
    OWNED=1
  fi
  FOUND=0
  for ((attempt = 0; attempt < 20; attempt++)); do
    if monitor_exists; then FOUND=1; break; fi
    sleep 0.25
  done
  if (( ! FOUND )); then
    echo "The Hyprland headless output did not appear." >&2
    exit 1
  fi
fi

if ! configure_monitor; then
  echo "Could not configure the Hyprland headless output mode ($RES)." >&2
  exit 1
fi

if [[ ! -f $PHYSICAL_STATE ]]; then
  STATE_TMP=$(mktemp "$STATE_DIR/physical-monitors.XXXXXX")
  printf '%s\n' "$PHYSICAL_MONITORS" > "$STATE_TMP"
  mv "$STATE_TMP" "$PHYSICAL_STATE"
  STATE_TMP=""
fi

STATE_TMP=$(mktemp "$STATE_DIR/state.XXXXXX")
# The first line marks an active session; older versions kept a counter there.
printf '1\n%s\n' "$OWNED" > "$STATE_TMP"
mv "$STATE_TMP" "$STATE_DIR/state"
STATE_TMP=""
STATE_WRITTEN=1
hypr_vmon_apply_physical_monitors disable "$PHYSICAL_STATE"
STATE_COMMITTED=1
