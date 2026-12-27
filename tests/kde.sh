#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT

source "$ROOT/tests/boost-args.sh"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# A $HOME containing spaces is deliberate: it must survive the whole
# prep-cmd round trip (Boost.Process tokenization plus the sandbox shell).
export HOME="$TMP/home with spaces"
export XDG_RUNTIME_DIR="$TMP/runtime"
export KD_STATE="$TMP/kscreen.json"
export KD_CALLS="$TMP/kscreen-calls.log"
export PATH="$TMP/bin:$PATH"
export FLATPAK_ID=dev.lizardbyte.app.Sunshine

mkdir -p "$HOME/.config/sunshine" \
  "$HOME/.var/app/$FLATPAK_ID/config/sunshine" \
  "$TMP/bin" "$XDG_RUNTIME_DIR"
printf '[{"name":"DP-1","enabled":true,"connected":true}]\n' > "$KD_STATE"
: > "$KD_CALLS"

cat > "$TMP/bin/kscreen-doctor" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
state="${KD_STATE:?}"
if [[ ${1:-} == --json ]]; then
  jq -c '{outputs: .}' "$state"
  exit 0
fi
arg=${1:-}
if [[ $arg == output.*.addCustomMode.* ]]; then
  # Plasma before 6.6 rejects the unknown setting with exit code 2.
  [[ -z ${KD_NO_CUSTOM_MODES:-} ]] || exit 2
  printf '%s\n' "$arg" >> "$KD_CALLS"
  exit 0
fi
if [[ $arg == output.*.mode.* ]]; then
  printf '%s\n' "$arg" >> "$KD_CALLS"
  exit 0
fi
if [[ $arg =~ ^output\.(.+)\.enable$ ]]; then
  name=${BASH_REMATCH[1]}
  jq --arg name "$name" \
    'if any(.[]; .name == $name) then map(if .name == $name then .enabled = true else . end) else . + [{name:$name,enabled:true,connected:true}] end' \
    "$state" > "$state.tmp"
  mv "$state.tmp" "$state"
  exit 0
fi
if [[ $arg =~ ^output\.(.+)\.disable$ ]]; then
  name=${BASH_REMATCH[1]}
  jq --arg name "$name" 'map(if .name == $name then .enabled = false else . end)' \
    "$state" > "$state.tmp"
  mv "$state.tmp" "$state"
  exit 0
fi
exit 0
MOCK

cat > "$TMP/bin/krfb-virtualmonitor" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
state="${KD_STATE:?}"
jq '. + [{name:"Virtual-sunshine-vmon",enabled:true,connected:true}]' \
  "$state" > "$state.tmp"
mv "$state.tmp" "$state"
# /proc/PID/cmdline must read "krfb-virtualmonitor" for is_vmon_process(),
# hence exec -a. The target is bash (not sleep): busybox dispatches applets
# by argv[0], so renaming sleep breaks it, while bash honors the trap and
# exits promptly on SIGTERM. The trap also kills the background sleep, which
# would otherwise keep the suite's stdout open for a minute.
exec -a krfb-virtualmonitor bash -c 'trap "kill \$!; exit" TERM INT; while sleep 60 & wait $!; do :; done'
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

cat > "$TMP/bin/ss" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK

cat > "$TMP/bin/systemctl" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK

chmod 755 "$TMP/bin/"*

source "$ROOT/modules/common.sh"
source "$ROOT/modules/vmon/kde/add.sh"
source "$ROOT/modules/vmon/kde/remove.sh"
source "$ROOT/modules/vmon/hyprland/common.sh"
source "$ROOT/modules/vmon/dispatch.sh"

native_unit() { printf '%s\n' sunshine.service; }

red='' yellow='' bold='' normal=''
IMMUTABLE=0
UNSUPPORTED_DISTRO=1
DISTRO=unsupported
SCRIPT_DIR=$ROOT
FLATPAK_UNIT=app-dev.lizardbyte.app.Sunshine.service
BIN_DIR="$HOME/.local/bin"
TEMP_FILES=()
XDG_CURRENT_DESKTOP=KDE
XDG_SESSION_TYPE=wayland

APP_CONF="$HOME/.var/app/$FLATPAK_ID/config/sunshine/apps.json"
UNIT=$FLATPAK_UNIT
CONF="$HOME/.var/app/$FLATPAK_ID/config/sunshine/sunshine.conf"
printf 'capture = kwin\noutput_name = physical-old\nport = 47990\n' > "$CONF"
CONF_BEFORE=$(<"$CONF")

pkg_install() {
  echo "unexpected package installation on an unsupported distro" >&2
  return 1
}
native_installed() { return 1; }
flatpak_installed() { return 0; }

# Creating apps.json ourselves would cost the user Sunshine's default apps.
if setup_vmon_kde >/dev/null 2>&1; then fail "setup ran before Sunshine created apps.json"; fi
[[ ! -e $APP_CONF && ! -e $BIN_DIR ]] || fail "a refused setup left files behind"
printf '{"env":{},"apps":[{"name":"Desktop"}]}\n' > "$APP_CONF"

# A session started by the hooks of 3.4.2 must be ended by those hooks first.
OLD_STATE="$XDG_RUNTIME_DIR/sunshine-vmon-$(id -u).state"
mkdir -p "$OLD_STATE"; touch "$OLD_STATE/config-path"
if setup_vmon_kde >/dev/null 2>&1; then fail "setup replaced the hooks of an active older session"; fi
rm -r "$OLD_STATE"

# An unsupported distro with the host tools already available must be able to
# configure the KDE monitor for a Flatpak Sunshine install.
setup_vmon_kde >/dev/null
[[ -f "$BIN_DIR/sunshine-vmon-common.sh" && -x "$BIN_DIR/sunshine-start-vmon" && -x "$BIN_DIR/sunshine-stop-vmon" ]] \
  || fail "KDE virtual-monitor hooks were not installed for the Flatpak setup"
[[ $(stat -c '%a' "$BIN_DIR/sunshine-vmon-common.sh") == 644 ]] \
  || fail "sunshine-vmon-common.sh is not mode 644"
[[ $(stat -c '%a' "$BIN_DIR/sunshine-start-vmon") == 755 ]] \
  || fail "sunshine-start-vmon is not mode 755"
jq -e '.apps | any(.[]; .name == "Virtual Monitor")' "$APP_CONF" >/dev/null \
  || fail "Virtual Monitor app was not written"
jq -e '.apps | any(.[]; .name == "Desktop")' "$APP_CONF" >/dev/null || fail "an existing app was lost"
grep -q '^ExecStopPost="' "$HOME/.config/systemd/user/$UNIT.d/vmon.conf" \
  || fail "ExecStopPost path is not quoted"

DO_CMD=$(jq -r '.apps[] | select(.name == "Virtual Monitor") | .["prep-cmd"][0].do' "$APP_CONF")
UNDO_CMD=$(jq -r '.apps[] | select(.name == "Virtual Monitor") | .["prep-cmd"][0].undo' "$APP_CONF")
[[ $DO_CMD == 'sh -c "flatpak-spawn --host'* ]] || fail "Flatpak hook was not generated"

# Run the prep-cmd the way Sunshine does: Boost.Process tokenizes the string
# without a shell, so a bare --env=VAR or a %q-quoted path with spaces breaks
# right here.
mapfile -t DO_ARGV < <(build_args "$DO_CMD")
SUNSHINE_CLIENT_WIDTH=2560 SUNSHINE_CLIENT_HEIGHT=1440 SUNSHINE_CLIENT_FPS=90 "${DO_ARGV[@]}"
grep -q '^output.Virtual-sunshine-vmon.addCustomMode.2560.1440.90000.full$' "$KD_CALLS" \
  || fail "Client geometry was not forwarded to the host"
grep -Fxq 'output.Virtual-sunshine-vmon.mode.2560x1440@90' "$KD_CALLS" \
  || fail "the custom mode was added but not selected"
[[ $(<"$CONF") == "$CONF_BEFORE" ]] || fail "the start hook changed sunshine.conf"
jq -e 'any(.[]; .name == "Virtual-sunshine-vmon" and .enabled == true)' "$KD_STATE" >/dev/null \
  || fail "virtual output was not enabled"
jq -e 'any(.[]; .name == "DP-1" and .enabled == false)' "$KD_STATE" >/dev/null \
  || fail "physical output was not disabled"

mapfile -t UNDO_ARGV < <(build_args "$UNDO_CMD")
"${UNDO_ARGV[@]}"
[[ $(<"$CONF") == "$CONF_BEFORE" ]] || fail "the stop hook changed sunshine.conf"
jq -e 'any(.[]; .name == "DP-1" and .enabled == true)' "$KD_STATE" >/dev/null \
  || fail "physical output was not restored"
# On a supported distro with the tools present, no package manager runs
# (the pkg_install stub above fails the setup if it is called).
UNSUPPORTED_DISTRO=0 DISTRO=fedora setup_vmon_kde >/dev/null || fail "setup reinstalled tools that were present"
echo "PASS KDE Flatpak virtual-monitor lifecycle"

KD_NO_CUSTOM_MODES=1 SUNSHINE_CLIENT_FPS=90 "$BIN_DIR/sunshine-start-vmon" >/dev/null 2>&1 \
  || fail "the virtual monitor failed on Plasma without custom modes"
jq -e 'any(.[]; .name == "DP-1" and .enabled == false)' "$KD_STATE" >/dev/null \
  || fail "the session did not start on Plasma without custom modes"
"$BIN_DIR/sunshine-stop-vmon"
echo "PASS KDE virtual monitor before Plasma 6.6"

# Crash: krfb died with the session and no hook ran. The next start recovers.
"$BIN_DIR/sunshine-start-vmon" >/dev/null 2>&1 || fail "start failed before the simulated crash"
kill "$(<"$XDG_RUNTIME_DIR/sunshine-vmon-$(id -u).pid")"
printf '[{"name":"DP-1","enabled":false,"connected":true}]\n' > "$KD_STATE"
"$BIN_DIR/sunshine-start-vmon" >/dev/null 2>&1 || fail "the start after a crashed session failed"
"$BIN_DIR/sunshine-stop-vmon"
jq -e 'any(.[]; .name == "DP-1" and .enabled == true)' "$KD_STATE" >/dev/null \
  || fail "the physical output stayed off after a crashed session"
echo "PASS KDE recovery after a crashed session"

# Sunshine accepts a config without an "apps" key; removal must handle it
# without touching the file or claiming a removal that did not happen.
printf '{"env":{}}\n' > "$APP_CONF"
out=$(remove_vmon 2>&1) || fail "removal failed on an apps-less config"
[[ $(<"$APP_CONF") == '{"env":{}}' ]] || fail "removal modified an apps-less config it did not need to change"
[[ $out != *"Entry removed"* ]] || fail "removal reported a removal that did not happen"
[[ ! -e "$BIN_DIR/sunshine-start-vmon" ]] || fail "KDE hooks were not removed"
echo "PASS KDE virtual-monitor removal with an apps-less config"
