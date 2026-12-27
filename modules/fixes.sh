# shellcheck shell=bash
# Shared globals are initialized by sunshine-setup.sh before this module is sourced.
# shellcheck disable=SC2154
# ---------- Error 503 ----------
# 0 = present, 1 = absent, 2 = unreadable file (message printed to stderr).
contains_503_setting() {
  local rc=0
  grep -Fxq 'KWIN_WAYLAND_NO_PERMISSION_CHECKS=1' "$1" || rc=$?
  if (( rc > 1 )); then
    echo "${red}Could not read $1.${normal}" >&2
    return 2
  fi
  return "$rc"
}

# KWin 6.8 removed KWIN_WAYLAND_NO_PERMISSION_CHECKS. An unknown version
# counts as supported.
kwin_supports_503_fix() {
  local version
  version=$(kwin_wayland --version 2>/dev/null) || return 0
  [[ $version =~ ([0-9]+)\.([0-9]+) ]] || return 0
  (( BASH_REMATCH[1] < 6 || (BASH_REMATCH[1] == 6 && BASH_REMATCH[2] < 8) ))
}

fix_503() {
  if ! kwin_supports_503_fix; then
    echo "${red}This fix has no effect on Plasma 6.8 or newer:${normal} KWin no longer reads KWIN_WAYLAND_NO_PERMISSION_CHECKS." >&2
    echo "  Restart Sunshine and check its log ('logs' command). KWin denies its screencast" >&2
    echo "  interface to sandboxed apps, so with the Flatpak try the native package." >&2
    echo "  If the fix was applied before an upgrade, '503-reset' removes it." >&2
    return 1
  fi
  if [[ "${XDG_SESSION_TYPE:-}" != wayland ]] || [[ "${XDG_CURRENT_DESKTOP:-}" != *KDE* ]]; then
    echo "  ${yellow}Warning:${normal} this fix assumes KDE Plasma on Wayland (current session: ${XDG_SESSION_TYPE:-?}, desktop: ${XDG_CURRENT_DESKTOP:-?})."
    ask_yes_no "Continue anyway?" || { echo "  Aborted."; return 0; }
  fi
  echo "  ${yellow}Security:${normal} this turns off KWin's permission checks for every app in your session:"
  echo "  any program can then record the screen or send fake input. Recent Sunshine versions"
  echo "  request their own permission, so update Sunshine first and use '503-reset' if you no longer need this."
  mkdir -p "$HOME/.config/environment.d"
  local conf="$HOME/.config/environment.d/98-sunshine-setup-503.conf"
  local legacy_conf="$HOME/.config/environment.d/98-kwin-no-permission-checks.conf"
  local status
  if [[ -f $legacy_conf ]]; then
    if contains_503_setting "$legacy_conf"; then
      echo "  Error 503 fix is already present in $legacy_conf."
      echo "  Use '503-reset' to remove this setting."
      return 0
    else
      status=$?
      (( status == 1 )) || return 1
    fi
  fi
  if [[ -e $conf ]]; then
    if contains_503_setting "$conf"; then
      echo "  Error 503 fix is already present in $conf."
    else
      status=$?
      if (( status != 1 )); then return 1; fi
      echo "${red}Refusing to overwrite existing file:${normal} $conf" >&2
      return 1
    fi
  else
    if ! printf 'KWIN_WAYLAND_NO_PERMISSION_CHECKS=1\n' > "$conf"; then
      echo "${red}Could not write $conf.${normal}" >&2
      return 1
    fi
    echo "  Written to $conf:"
  fi
  sed 's/^/    /' "$conf"
  echo "  ${yellow}Log out and back in (or reboot)${normal} for the variable to take effect in KWin."
}

remove_503_setting_from_file() {
  local conf=$1 tmp rc=0
  [[ -f $conf ]] || return 0
  if ! contains_503_setting "$conf"; then
    rc=$?
    if (( rc == 1 )); then return 0; fi   # setting not present
    return 1
  fi

  tmp=$(mktemp "${conf}.sunshine-setup.XXXXXX") || return 1
  TEMP_FILES+=("$tmp")
  # grep -v exits 1 when nothing remains (file held only the setting) and
  # >1 on read errors; capture $? before the if inverts it.
  rc=0
  grep -Fvx 'KWIN_WAYLAND_NO_PERMISSION_CHECKS=1' "$conf" > "$tmp" || rc=$?
  if (( rc > 1 )); then
    rm -f -- "$tmp"
    echo "${red}Could not read $conf.${normal}" >&2
    return 1
  fi
  if [[ -s $tmp ]]; then
    if ! chmod --reference="$conf" "$tmp" || ! mv -f -- "$tmp" "$conf"; then
      rm -f -- "$tmp"
      echo "${red}Could not update $conf.${normal}" >&2
      return 1
    fi
  else
    rm -f -- "$tmp" "$conf"
  fi
}

reset_503() {
  local conf found=0 status
  for conf in "$HOME/.config/environment.d/98-sunshine-setup-503.conf" \
              "$HOME/.config/environment.d/98-kwin-no-permission-checks.conf"; do
    [[ -f $conf ]] || continue
    if contains_503_setting "$conf"; then
      remove_503_setting_from_file "$conf" || return 1
      found=1
      echo "  Removed the Error 503 setting from $conf."
    else
      status=$?
      (( status == 1 )) || return 1
    fi
  done
  if (( ! found )); then
    echo "  No Sunshine Error 503 setting to revert."
    return 0
  fi
  echo "  Error 503 fix reverted. Log out and back in (or reboot) for the change to take effect."
}
