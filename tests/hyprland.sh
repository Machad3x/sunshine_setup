#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT

source "$ROOT/tests/boost-args.sh"

# A $HOME containing spaces is deliberate: it must survive the whole
# prep-cmd round trip (Boost.Process tokenization plus the sandbox shell).
export HOME="$TMP/home with spaces"
export XDG_RUNTIME_DIR="$TMP/runtime"
export FLATPAK_ID=dev.lizardbyte.app.Sunshine
export HYPR_MOCK_STATE="$TMP/monitors.json"
export HYPR_MOCK_CALLS="$TMP/calls.log"
export HYPR_MOCK_ENV="$TMP/hook-env"
export PATH="$TMP/bin:$PATH"
mkdir -p "$HOME/.config/sunshine" "$HOME/.var/app/$FLATPAK_ID/config/sunshine" \
  "$TMP/bin" "$XDG_RUNTIME_DIR"
printf '[]\n' > "$HYPR_MOCK_STATE"
: > "$HYPR_MOCK_CALLS"

cat > "$TMP/bin/hyprctl" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
case ${1:-} in
  monitors)
    [[ ${2:-} == -j ]] || exit 2
    cat "$HYPR_MOCK_STATE"
    ;;
  output)
    case ${2:-} in
      create)
        [[ ${3:-} == headless ]] || exit 2
        jq --arg name "${4:?}" '. + [{name:$name}]' "$HYPR_MOCK_STATE" > "$HYPR_MOCK_STATE.tmp"
        mv "$HYPR_MOCK_STATE.tmp" "$HYPR_MOCK_STATE"
        ;;
      remove)
        jq --arg name "${3:?}" '[.[] | select(.name != $name)]' "$HYPR_MOCK_STATE" > "$HYPR_MOCK_STATE.tmp"
        mv "$HYPR_MOCK_STATE.tmp" "$HYPR_MOCK_STATE"
        ;;
      *) exit 2 ;;
    esac
    ;;
  eval)
    if [[ -n ${HYPR_MOCK_NO_LUA:-} ]]; then
      echo "eval is only supported with the lua config manager"
      exit 0
    fi
    printf '%s\n' "$2" >> "$HYPR_MOCK_CALLS"
    printf '%s' "${WAYLAND_DISPLAY:-}" > "$HYPR_MOCK_ENV"
    if [[ $2 =~ output[[:space:]]*=[[:space:]]*\"([^\"]+)\" ]]; then
      monitor_name=${BASH_REMATCH[1]}
      if [[ $2 =~ disabled[[:space:]]*=[[:space:]]*true ]]; then
        mode=disable
      elif [[ $2 =~ mode[[:space:]]*=[[:space:]]*\"([^\"]+)\" ]]; then
        mode=${BASH_REMATCH[1]}
      else
        mode=""
      fi
      if [[ -n $mode ]]; then
        if [[ $monitor_name == "${HYPR_MOCK_EVAL_FAIL_NAME:-}" ]] \
            && ! [[ $2 =~ disabled[[:space:]]*=[[:space:]]*false ]]; then
          exit 1
        elif [[ $mode == disable ]]; then
          if [[ $monitor_name != "${HYPR_MOCK_EVAL_NOOP_NAME:-}" ]]; then
            jq --arg name "$monitor_name" '[.[] | select(.name != $name)]' "$HYPR_MOCK_STATE" > "$HYPR_MOCK_STATE.tmp"
            mv "$HYPR_MOCK_STATE.tmp" "$HYPR_MOCK_STATE"
          fi
        elif [[ $monitor_name == "${HYPR_MOCK_EVAL_RESTORE_FAIL_NAME:-}" ]]; then
          jq --arg name "$monitor_name" 'map(select(.name != $name))' "$HYPR_MOCK_STATE" > "$HYPR_MOCK_STATE.tmp"
          mv "$HYPR_MOCK_STATE.tmp" "$HYPR_MOCK_STATE"
        elif [[ $monitor_name == DP-1 || $monitor_name == HDMI-A-1 ]]; then
          if [[ $2 =~ position[[:space:]]*=[[:space:]]*\"([^\"]+)\" ]]; then
            position=${BASH_REMATCH[1]}
          fi
          if [[ $2 =~ scale[[:space:]]*=[[:space:]]*([0-9.]+) ]]; then
            scale=${BASH_REMATCH[1]}
          fi
          if [[ $2 =~ transform[[:space:]]*=[[:space:]]*([0-9]+) ]]; then
            transform=${BASH_REMATCH[1]}
          fi
          resolution=${mode%@*}
          refresh=${mode#*@}
          width=${resolution%x*}
          height=${resolution#*x}
          x=${position%x*}
          y=${position#*x}
          jq --arg name "$monitor_name" --argjson width "$width" --argjson height "$height" \
            --argjson refresh "$refresh" --argjson x "$x" --argjson y "$y" \
            --argjson scale "$scale" --argjson transform "$transform" \
            'map(select(.name != $name)) + [{name:$name,description:($name + " Physical Monitor"),width:$width,height:$height,refreshRate:$refresh,x:$x,y:$y,scale:$scale,transform:$transform}]' \
            "$HYPR_MOCK_STATE" > "$HYPR_MOCK_STATE.tmp"
          mv "$HYPR_MOCK_STATE.tmp" "$HYPR_MOCK_STATE"
        fi
      fi
    fi
    printf 'ok\n'
    ;;
  # No keyword branch on purpose: keyword monitor is unsupported by modern
  # Hyprland (Lua config), so any call falls through to *) and fails the tests.
  *) printf 'Unexpected hyprctl args: %s\n' "$*" >&2; exit 2 ;;
esac
MOCK

cat > "$TMP/bin/flatpak-spawn" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
while (($#)); do
  case $1 in
    --host) shift ;;
    --env=*)
      # The real flatpak-spawn rejects --env without a VALUE part
      # ("Invalid env format"), so the mock must do the same.
      kv=${1#--env=}
      [[ $kv == *=* ]] || { echo "flatpak-spawn: Invalid env format: $1" >&2; exit 1; }
      export "$kv"
      shift ;;
    *) break ;;
  esac
done
exec "$@"
MOCK
chmod 755 "$TMP/bin/hyprctl" "$TMP/bin/flatpak-spawn"

source "$ROOT/modules/common.sh"
source "$ROOT/modules/vmon/hyprland/common.sh"
source "$ROOT/modules/vmon/hyprland/add.sh"
source "$ROOT/modules/vmon/hyprland/remove.sh"
red='' normal='' bold='' IMMUTABLE=0
TEMP_FILES=()
BIN_DIR=$HOME/.local/bin
SCRIPT_DIR=$ROOT
FLATPAK_UNIT=app-dev.lizardbyte.app.Sunshine.service
UNIT=sunshine.service
native_unit() { echo sunshine.service; }
systemctl() { :; }
TEST_MODE=native
pick_mode() {
  MODE=$TEST_MODE
  if [[ $MODE == native ]]; then
    APP_CONF="$HOME/.config/sunshine/apps.json"
  else
    APP_CONF="$HOME/.var/app/$FLATPAK_ID/config/sunshine/apps.json"
  fi
}

NATIVE_CONF="$HOME/.config/sunshine/sunshine.conf"
NATIVE_APPS="$HOME/.config/sunshine/apps.json"
printf 'capture = x11\noutput_name = old-output\nport = 47990\n' > "$NATIVE_CONF"
printf '{"env":{},"apps":[]}\n' > "$NATIVE_APPS"
chmod 644 "$NATIVE_APPS"
if HYPR_MOCK_NO_LUA=1 setup_vmon_hyprland >/dev/null 2>&1; then
  echo "Setup accepted a session without the Lua API" >&2; exit 1
fi
grep -q '^capture = x11$' "$NATIVE_CONF" || { echo "A refused setup changed the config" >&2; exit 1; }
setup_vmon_hyprland >/dev/null
grep -q '^capture = wlr$' "$NATIVE_CONF" || { echo "Native capture config not set" >&2; exit 1; }
grep -q '^output_name = sunshine-vmon$' "$NATIVE_CONF" || { echo "Native output name not set" >&2; exit 1; }
jq -e '.apps | any(.[]; .name == "Virtual Monitor (Hyprland)")' "$NATIVE_APPS" >/dev/null
[[ $(stat -c '%a' "$NATIVE_APPS") == 644 ]] || { echo "apps.json permissions were not preserved on add" >&2; exit 1; }

DROPIN="$HOME/.config/systemd/user/$UNIT.d/vmon-hyprland.conf"
grep -Fxq "ExecStopPost=-\"$HOME/.local/bin/sunshine-stop-hyprland-vmon\"" "$DROPIN" \
  || { echo "Crash recovery drop-in was not written" >&2; exit 1; }

START="$HOME/.local/bin/sunshine-start-hyprland-vmon"
STOP="$HOME/.local/bin/sunshine-stop-hyprland-vmon"
RUNTIME="$HOME/.local/bin/sunshine-hyprland-vmon-runtime.sh"
[[ -x $START && -x $STOP && -x $RUNTIME ]] || { echo "Lifecycle hooks were not installed" >&2; exit 1; }

SUNSHINE_CLIENT_WIDTH=2560 SUNSHINE_CLIENT_HEIGHT=1440 SUNSHINE_CLIENT_FPS=90 "$START"
grep -q '2560x1440@90' "$HYPR_MOCK_CALLS" || { echo "Client mode was not applied" >&2; exit 1; }
SUNSHINE_CLIENT_WIDTH=2560 SUNSHINE_CLIENT_HEIGHT=1440 SUNSHINE_CLIENT_FPS=90 "$START"
STATE_DIR="$XDG_RUNTIME_DIR/sunshine-hyprland-vmon-$(id -u)"
jq -e 'length == 1 and .[0].name == "sunshine-vmon"' "$HYPR_MOCK_STATE" >/dev/null
"$STOP"
jq -e 'length == 0' "$HYPR_MOCK_STATE" >/dev/null
[[ ! -e $STATE_DIR/state ]] || { echo "State was not removed after final stop" >&2; exit 1; }
echo "PASS Hyprland native lifecycle and repeated start"

DP1='{"name":"DP-1","description":"Dell","width":1920,"height":1080,"refreshRate":60,"x":0,"y":0,"scale":1,"transform":0}'
only_dp1() {
  jq -e 'length == 1 and .[0].name == "DP-1"' "$HYPR_MOCK_STATE" >/dev/null && [[ ! -e $STATE_DIR/state ]] \
    || { echo "$1: $(<"$HYPR_MOCK_STATE")" >&2; exit 1; }
}
# Sunshine crashed (no undo hook), then a second session ran normally.
printf '[%s]\n' "$DP1" > "$HYPR_MOCK_STATE"
"$START"; "$START"; "$STOP"
only_dp1 "Physical output stayed off after a crashed session"
# The compositor was restarted after the crash: outputs are back to normal.
"$START"; printf '[%s]\n' "$DP1" > "$HYPR_MOCK_STATE"; "$START"
jq -e 'length == 1 and .[0].name == "sunshine-vmon"' "$HYPR_MOCK_STATE" >/dev/null \
  || { echo "Physical output was not disabled when taking over a stale session" >&2; exit 1; }
"$STOP"
only_dp1 "Physical output was not restored after taking over a stale session"
# A failed takeover must restore the displays and leave nothing behind.
"$START"
if HYPR_MOCK_EVAL_FAIL_NAME=sunshine-vmon "$START" >/dev/null 2>&1; then
  echo "A failed takeover was ignored" >&2; exit 1
fi
only_dp1 "A failed takeover left displays off"
# State written by an older version with an inflated counter.
"$START"; printf '2\n1\n' > "$STATE_DIR/state"; "$STOP"
only_dp1 "An old reference counter kept the displays off"
printf '[]\n' > "$HYPR_MOCK_STATE"
echo "PASS Hyprland recovery after a crashed session"

printf '[{"name":"DP-1","description":"Dell Physical Monitor","width":1920,"height":1080,"refreshRate":60,"x":0,"y":0,"scale":1,"transform":0}]\n' \
  > "$HYPR_MOCK_STATE"
"$START"
grep -q 'hl.monitor({ output = "DP-1", disabled = true })' "$HYPR_MOCK_CALLS" \
  || { echo "Current Hyprland monitor-disable API was not used" >&2; exit 1; }
jq -e 'length == 1 and .[0].name == "sunshine-vmon"' "$HYPR_MOCK_STATE" >/dev/null \
  || { echo "Current Hyprland API did not disable the physical output" >&2; exit 1; }
"$STOP"
grep -q 'output = "DP-1".*disabled = false' "$HYPR_MOCK_CALLS" \
  || { echo "Current Hyprland monitor-enable API was not used" >&2; exit 1; }
jq -e 'length == 1 and .[0].name == "DP-1"' "$HYPR_MOCK_STATE" >/dev/null \
  || { echo "Current Hyprland API did not restore the physical output" >&2; exit 1; }
echo "PASS Hyprland current monitor API suspend and restore"

printf '[{"name":"DP-1","description":"Dell Inc. Physical Monitor","width":2560,"height":1440,"refreshRate":59.95,"x":0,"y":0,"scale":1,"transform":0},{"name":"HDMI-A-1","width":1920,"height":1080,"refreshRate":60,"x":2560,"y":0,"scale":1,"transform":0},{"name":"HEADLESS-1","description":"Headless monitor","width":1920,"height":1080,"refreshRate":60,"x":4480,"y":0,"scale":1,"transform":0}]\n' \
  > "$HYPR_MOCK_STATE"
"$START"
jq -e 'length == 2 and any(.[]; .name == "sunshine-vmon") and any(.[]; .name == "HEADLESS-1") and all(.[]; .name != "DP-1")' \
  "$HYPR_MOCK_STATE" >/dev/null || { echo "Physical output was not disabled selectively" >&2; exit 1; }
grep -q 'hl.monitor({ output = "DP-1", disabled = true })' "$HYPR_MOCK_CALLS" \
  || { echo "Physical output disable command was not issued" >&2; exit 1; }
grep -q 'hl.monitor({ output = "HDMI-A-1", disabled = true })' "$HYPR_MOCK_CALLS" \
  || { echo "Physical output without a description was not disabled" >&2; exit 1; }
"$STOP"
jq -e 'length == 3 and any(.[]; .name == "DP-1") and any(.[]; .name == "HDMI-A-1") and any(.[]; .name == "HEADLESS-1") and all(.[]; .name != "sunshine-vmon")' \
  "$HYPR_MOCK_STATE" >/dev/null || { echo "Physical output was not restored" >&2; exit 1; }
grep -q 'hl.monitor({ output = "DP-1", mode = "2560x1440@59.95", position = "0x0", scale = 1, transform = 0, disabled = false })' "$HYPR_MOCK_CALLS" \
  || { echo "Physical output mode was not restored" >&2; exit 1; }
grep -q 'hl.monitor({ output = "HDMI-A-1", mode = "1920x1080@60", position = "2560x0", scale = 1, transform = 0, disabled = false })' "$HYPR_MOCK_CALLS" \
  || { echo "Physical output without a description was not restored" >&2; exit 1; }
printf '[]\n' > "$HYPR_MOCK_STATE"
echo "PASS Hyprland multi-monitor suspend, headless filtering and restore"

printf '[{"name":"DP-1","description":"Dell Inc. Physical Monitor","width":2560,"height":1440,"refreshRate":59.95,"x":0,"y":0,"scale":1,"transform":0},{"name":"HDMI-A-1","description":"Dell Inc. Physical Monitor","width":1920,"height":1080,"refreshRate":60,"x":2560,"y":0,"scale":1,"transform":0}]\n' \
  > "$HYPR_MOCK_STATE"
HYPR_MOCK_EVAL_RESTORE_FAIL_NAME=HDMI-A-1 "$START" >/dev/null
if HYPR_MOCK_EVAL_RESTORE_FAIL_NAME=HDMI-A-1 "$STOP" >/dev/null 2>&1; then
  echo "Monitor restoration failure was ignored" >&2
  exit 1
fi
jq -e 'length == 2 and any(.[]; .name == "sunshine-vmon") and any(.[]; .name == "DP-1") and all(.[]; .name != "HDMI-A-1")' \
  "$HYPR_MOCK_STATE" >/dev/null || { echo "Failed restore left the physical monitor state inconsistent" >&2; exit 1; }
[[ -e $STATE_DIR/state && -e $STATE_DIR/physical-monitors.json ]] \
  || { echo "Failed restore did not leave state intact for recovery" >&2; exit 1; }
rm -f -- "$STATE_DIR/state" "$STATE_DIR/physical-monitors.json" "$STATE_DIR/lock"
rmdir "$STATE_DIR" 2>/dev/null || true
printf '[]\n' > "$HYPR_MOCK_STATE"
echo "PASS Hyprland physical-output restore verification"

printf '[{"name":"DP-1","description":"Dell Inc. Physical Monitor","width":2560,"height":1440,"refreshRate":59.95,"x":0,"y":0,"scale":1,"transform":0}]\n' \
  > "$HYPR_MOCK_STATE"
if HYPR_MOCK_EVAL_NOOP_NAME=DP-1 "$START" >/dev/null 2>&1; then
  echo "Silent physical-output disable failure was not detected" >&2
  exit 1
fi
jq -e 'length == 1 and .[0].name == "DP-1"' "$HYPR_MOCK_STATE" >/dev/null \
  || { echo "Silent disable failure did not roll back cleanly" >&2; exit 1; }
[[ ! -e $STATE_DIR/state && ! -e $STATE_DIR/physical-monitors.json ]] \
  || { echo "Silent disable failure left active lifecycle state behind" >&2; exit 1; }
printf '[]\n' > "$HYPR_MOCK_STATE"
echo "PASS Hyprland silent physical-output disable failure"

printf '[{"name":"DP-1","description":"DP-1 Physical Monitor","width":2560,"height":1440,"refreshRate":59.95,"x":0,"y":0,"scale":1,"transform":0},{"name":"HDMI-A-1","description":"HDMI-A-1 Physical Monitor","width":1920,"height":1080,"refreshRate":60,"x":2560,"y":0,"scale":1,"transform":0}]\n' \
  > "$HYPR_MOCK_STATE"
if HYPR_MOCK_EVAL_FAIL_NAME=HDMI-A-1 "$START" >/dev/null 2>&1; then
  echo "Partial physical-output disable failure was ignored" >&2
  exit 1
fi
jq -e 'length == 2 and any(.[]; .name == "DP-1") and any(.[]; .name == "HDMI-A-1")' \
  "$HYPR_MOCK_STATE" >/dev/null || {
    echo "Failed start did not restore disabled physical outputs: $(<"$HYPR_MOCK_STATE")" >&2
    exit 1
  }
[[ ! -e $STATE_DIR/state && ! -e $STATE_DIR/physical-monitors.json ]] \
  || { echo "Failed start left active lifecycle state behind" >&2; exit 1; }
printf '[]\n' > "$HYPR_MOCK_STATE"
echo "PASS Hyprland failed-start physical output rollback"

if SUNSHINE_CLIENT_WIDTH=1920 SUNSHINE_CLIENT_HEIGHT=1080 SUNSHINE_CLIENT_FPS=75 \
    HYPR_MOCK_EVAL_FAIL_NAME=sunshine-vmon "$START" >/dev/null 2>&1; then
  echo "Monitor configuration failure was ignored" >&2
  exit 1
fi
grep -q 'hl.monitor({ output = "sunshine-vmon", mode = "1920x1080@75", position = "9999x0", scale = 1 })' "$HYPR_MOCK_CALLS" \
  || { echo "Custom client FPS was not requested via eval" >&2; exit 1; }
jq -e 'length == 0' "$HYPR_MOCK_STATE" >/dev/null \
  || { echo "Failed start left a headless output behind" >&2; exit 1; }
[[ ! -e $STATE_DIR/state ]] || { echo "Failed start committed reference state" >&2; exit 1; }
echo "PASS Hyprland configure-failure cleanup and custom FPS"

printf '[{"name":"sunshine-vmon"}]\n' > "$HYPR_MOCK_STATE"
if "$START" >/dev/null 2>&1; then
  echo "Existing unmanaged output was altered" >&2
  exit 1
fi
jq -e 'length == 1 and .[0].name == "sunshine-vmon"' "$HYPR_MOCK_STATE" >/dev/null
printf '[]\n' > "$HYPR_MOCK_STATE"

remove_vmon_hyprland >/dev/null
grep -q '^capture = x11$' "$NATIVE_CONF" || { echo "Native capture setting was not restored" >&2; exit 1; }
grep -q '^output_name = old-output$' "$NATIVE_CONF" || { echo "Native output name was not restored" >&2; exit 1; }
[[ $(stat -c '%a' "$NATIVE_APPS") == 644 ]] || { echo "apps.json permissions were not preserved on remove" >&2; exit 1; }
[[ ! -e $START && ! -e $STOP ]] || { echo "Native hooks were not removed" >&2; exit 1; }
[[ ! -e $DROPIN ]] || { echo "Crash recovery drop-in was not removed" >&2; exit 1; }
[[ ! -e $RUNTIME ]] || { echo "Native runtime helper was not removed" >&2; exit 1; }
echo "PASS Hyprland unmanaged-output protection and native restore"

FLATPAK_CONF="$HOME/.var/app/$FLATPAK_ID/config/sunshine/sunshine.conf"
FLATPAK_APPS="$HOME/.var/app/$FLATPAK_ID/config/sunshine/apps.json"
printf 'capture = wayland\noutput_name = original-flatpak\n' > "$FLATPAK_CONF"
printf '{"env":{},"apps":[]}\n' > "$FLATPAK_APPS"
chmod 644 "$FLATPAK_APPS"
TEST_MODE=flatpak
export WAYLAND_DISPLAY='wayland test display'
setup_vmon_hyprland >/dev/null
[[ $(stat -c '%a' "$FLATPAK_APPS") == 644 ]] || { echo "Flatpak apps.json permissions were not preserved on add" >&2; exit 1; }
DO_CMD=$(jq -r '.apps[] | select(.name == "Virtual Monitor (Hyprland)") | .["prep-cmd"][0].do' "$FLATPAK_APPS")
UNDO_CMD=$(jq -r '.apps[] | select(.name == "Virtual Monitor (Hyprland)") | .["prep-cmd"][0].undo' "$FLATPAK_APPS")
[[ $DO_CMD == 'sh -c "flatpak-spawn --host'* ]] || { echo "Flatpak host hook was not generated" >&2; exit 1; }
# Run the prep-cmd the way Sunshine does: Boost.Process tokenizes the string
# without a shell, so a bare --env=VAR or a %q-quoted path with spaces breaks
# right here.
mapfile -t DO_ARGV < <(build_args "$DO_CMD")
SUNSHINE_CLIENT_WIDTH=1600 SUNSHINE_CLIENT_HEIGHT=900 SUNSHINE_CLIENT_FPS=120 "${DO_ARGV[@]}"
grep -q '1600x900@120' "$HYPR_MOCK_CALLS" || { echo "Flatpak client mode was not passed to host" >&2; exit 1; }
[[ $(<"$HYPR_MOCK_ENV") == 'wayland test display' ]] \
  || { echo "Flatpak command environment was not preserved" >&2; exit 1; }
mapfile -t UNDO_ARGV < <(build_args "$UNDO_CMD")
"${UNDO_ARGV[@]}"
jq -e 'length == 0' "$HYPR_MOCK_STATE" >/dev/null
remove_vmon_hyprland >/dev/null
grep -q '^capture = wayland$' "$FLATPAK_CONF" || { echo "Flatpak capture setting was not restored" >&2; exit 1; }
grep -q '^output_name = original-flatpak$' "$FLATPAK_CONF" || { echo "Flatpak output name was not restored" >&2; exit 1; }
[[ $(stat -c '%a' "$FLATPAK_APPS") == 644 ]] || { echo "Flatpak apps.json permissions were not preserved on remove" >&2; exit 1; }
echo "PASS Hyprland Flatpak hooks and config restore"
