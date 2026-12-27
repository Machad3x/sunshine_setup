#!/usr/bin/env bash
set -euo pipefail
umask 077
source "${BASH_SOURCE[0]%/*}/sunshine-hyprland-vmon-runtime.sh"
hypr_vmon_resolve_session

NAME=$HYPR_VMON_NAME
STATE_DIR=$(hypr_vmon_runtime_state_dir)
PHYSICAL_STATE="$STATE_DIR/physical-monitors.json"
[[ -d $STATE_DIR ]] || exit 0
exec 9>"$STATE_DIR/lock"
flock -x 9
[[ -f $STATE_DIR/state || -f $PHYSICAL_STATE ]] || exit 0

# One Sunshine app runs at a time, so stopping always ends the session. The
# first state line is ignored: older versions kept a reference counter there.
# Without a state file, the snapshot of an interrupted start is restored.
OWNED=0
if [[ -f $STATE_DIR/state ]]; then
  local_state=()
  mapfile -t local_state < "$STATE_DIR/state"
  [[ ${#local_state[@]} == 2 && ${local_state[1]} == [01] ]] \
    || { echo "Invalid Hyprland virtual-monitor state." >&2; exit 1; }
  OWNED=${local_state[1]}
fi

if [[ -f $PHYSICAL_STATE ]]; then
  hypr_vmon_apply_physical_monitors restore "$PHYSICAL_STATE"
fi

if (( OWNED )); then
  if hyprctl monitors -j | jq -e --arg name "$NAME" 'type == "array" and any(.[]; .name == $name)' >/dev/null 2>&1; then
    hyprctl output remove "$NAME"
  fi
fi
rm -f -- "$STATE_DIR/state" "$PHYSICAL_STATE" "$STATE_DIR/lock"
rmdir "$STATE_DIR" 2>/dev/null || true
