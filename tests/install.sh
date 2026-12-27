#!/usr/bin/env bash
# Install and service-repair scenarios with every external command stubbed.
# Menu actions run as `action || true`, which disables errexit inside them, so
# each scenario is called from an `if`/`||` context on purpose.
# shellcheck disable=SC2034,SC2317  # globals and stubs are used by the sourced modules
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"
CALLS="$TMP/calls"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}
called() { grep -Fq -- "$1" "$CALLS"; }

for module in common service install; do
  # shellcheck source=/dev/null
  source "$ROOT/modules/$module.sh"
done
red='' green='' yellow='' cyan='' dim='' normal='' bold=''
IMMUTABLE=0 UNSUPPORTED_DISTRO=0 TEMP_FILES=()
FLATPAK_ID=dev.lizardbyte.app.Sunshine
FLATPAK_UNIT=app-dev.lizardbyte.app.Sunshine.service
native_unit() { echo sunshine.service; }
debian_native_ok() { return 0; }
apt_update_once() { return 0; }
pkg_install() { fail "unexpected package installation: $*"; }
systemctl() { echo "systemctl $*" >> "$CALLS"; }
sudo() { echo "sudo $*" >> "$CALLS"; }
sleep() { :; }

# The status screen caches "not installed" before the user picks Install.
flatpak() {
  case $1 in
    info) [[ -e $TMP/flatpak-installed ]] ;;
    install) touch "$TMP/flatpak-installed" ;;
  esac
}
: > "$CALLS"
if flatpak_installed; then fail "Flatpak should start as not installed"; fi
install_flatpak user >"$TMP/out" 2>&1 || fail "menu Flatpak install failed: $(<"$TMP/out")"
called "systemctl --user enable $FLATPAK_UNIT" || fail "menu Flatpak install did not enable the service"
called "systemctl --user restart $FLATPAK_UNIT" || fail "menu Flatpak install did not start the service"
echo "PASS Flatpak install from the menu configures the service"

# A failed .deb download must not disable a working Flatpak or claim success.
DISTRO=ubuntu ID=ubuntu VERSION_ID=24.04
dpkg() { echo amd64; }
curl() { return 22; }
: > "$CALLS"
if install_native >"$TMP/out" 2>&1; then fail "a failed .deb download was reported as success"; fi
if grep -q 'Native Sunshine installed' "$TMP/out"; then fail "a failed install printed the success message"; fi
if called "disable --now $FLATPAK_UNIT"; then fail "a failed native install disabled the Flatpak service"; fi
echo "PASS failed .deb download aborts the native install"

# The .deb must match the SHA-256 published in the release metadata.
DEB_NAME=sunshine_1.2-1+ubuntu24.04_amd64.deb
DEB_SHA=$(printf 'good package' | sha256sum | cut -d' ' -f1)
curl() {
  case $* in
    *api.github.com*) printf '{"tag_name":"v1.2","assets":[{"name":"%s","digest":"sha256:%s"}]}\n' "$DEB_NAME" "$DEB_SHA" ;;
    *"/$DEB_NAME"*) printf '%s' "$DEB_BODY" > "${!#}" ;;
    *) return 22 ;;
  esac
}
dpkg-deb() { return 0; }
: > "$CALLS"
DEB_BODY='tampered'
if install_deb ubuntu 24.04 >"$TMP/out" 2>&1; then fail "a .deb with the wrong checksum was accepted"; fi
if called 'apt-get install'; then fail "a .deb with the wrong checksum reached apt"; fi
DEB_BODY='good package'
install_deb ubuntu 24.04 >"$TMP/out" 2>&1 || fail "a valid .deb was rejected: $(<"$TMP/out")"
called 'apt-get install' || fail "a valid .deb was not installed"
echo "PASS .deb checksum verification"

# Native and Flatpak ship the same unit name; the Flatpak copy in ~/.config
# must not hide the native unit, and must come back for the Flatpak.
eval "$(sed -n '/^native_unit() {/,/^}/p' "$ROOT/sunshine-setup.sh")"
SYSTEM_UNIT_DIRS=("$TMP/usr-units")
USER_UNITS="$HOME/.config/systemd/user"
mkdir -p "$TMP/usr-units" "$USER_UNITS" "$TMP/bin"
printf '[Service]\nExecStart=/usr/bin/sunshine\n' > "$TMP/usr-units/$FLATPAK_UNIT"
printf '[Service]\nExecStart=flatpak run --command=sunshine %s\n' "$FLATPAK_ID" > "$USER_UNITS/$FLATPAK_UNIT"
printf '#!/bin/sh\n' > "$TMP/bin/sunshine"; chmod +x "$TMP/bin/sunshine"
native_installed() { return 0; }
: > "$CALLS"
PATH="$TMP/bin:$PATH" repair_native_startup >/dev/null || fail "native repair failed"
[[ ! -e $USER_UNITS/$FLATPAK_UNIT && -f $USER_UNITS/$FLATPAK_UNIT.flatpak ]] \
  || fail "the Flatpak unit still hides the native one"
called "systemctl --user enable $(native_unit)" || fail "the native unit was not enabled"
mkdir -p "$USER_UNITS/sunshine.service.d"; touch "$USER_UNITS/sunshine.service.d/00-sunshine-setup.conf"
repair_flatpak_startup >/dev/null || fail "Flatpak repair failed"
[[ ! -e $USER_UNITS/sunshine.service.d/00-sunshine-setup.conf ]] || fail "the outdated alias drop-in was kept"
grep -q 'flatpak run' "$USER_UNITS/$FLATPAK_UNIT" || fail "the Flatpak unit was not put back"
rm -rf "$TMP/usr-units"; mkdir "$TMP/usr-units"
PATH="$TMP/bin:$PATH" repair_native_startup >/dev/null || fail "native repair without a packaged unit failed"
[[ -f $USER_UNITS/$FLATPAK_UNIT ]] || fail "the only available unit was moved away"
if [[ ! -e /usr/lib/systemd/user/sunshine.service && ! -e /etc/systemd/user/sunshine.service ]]; then
  ln -s "$FLATPAK_UNIT" "$USER_UNITS/sunshine.service"
  [[ $(native_unit) == "$FLATPAK_UNIT" ]] || fail "the enable alias was taken for a native unit"
fi
echo "PASS native and Flatpak units with the same name"
