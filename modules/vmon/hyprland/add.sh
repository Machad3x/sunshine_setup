# shellcheck shell=bash
# Hyprland virtual-monitor setup.
# shellcheck disable=SC2154

setup_vmon_hyprland() {
  local conf start_script stop_script runtime_script app_name do_cmd undo_cmd dropin
  app_name="Virtual Monitor (Hyprland)"

  if ! command -v hyprctl >/dev/null 2>&1; then
    echo "${red}hyprctl was not found. Run this from an active Hyprland session.${normal}" >&2
    return 1
  fi
  if ! command -v jq >/dev/null 2>&1; then
    if (( IMMUTABLE )); then
      echo "${red}jq is required on the host. Install it through the system's supported layering method.${normal}" >&2
      return 1
    fi
    pkg_install jq || return 1
  fi
  if ! command -v flock >/dev/null 2>&1; then
    echo "${red}'flock' is required for safe Hyprland monitor lifecycle handling.${normal}" >&2
    echo "  It is provided by the 'util-linux' package." >&2
    return 1
  fi
  if ! hyprctl monitors -j | jq -e 'type == "array"' >/dev/null 2>&1; then
    echo "${red}Could not connect to the active Hyprland compositor.${normal}" >&2
    return 1
  fi
  # The hooks need the Lua API, which Hyprland only offers with a Lua config.
  if [[ $(hyprctl eval 'assert(hl.monitor)' 2>/dev/null) != ok ]]; then
    echo "${red}This Hyprland session does not accept 'hyprctl eval' with hl.monitor.${normal}" >&2
    echo "  The virtual monitor needs Hyprland 0.55 or newer running a Lua config (hyprland.lua)." >&2
    return 1
  fi

  pick_mode || return 1
  vmon_require_apps_conf || return 1
  if [[ $MODE == flatpak ]]; then
    conf=$(hypr_vmon_flatpak_config)
  else
    conf=$(hypr_vmon_native_config)
  fi
  if [[ ! -f $conf ]]; then
    echo "${red}Sunshine configuration not found at $conf. Start Sunshine once, then retry.${normal}" >&2
    return 1
  fi

  start_script="$BIN_DIR/sunshine-start-hyprland-vmon"
  stop_script="$BIN_DIR/sunshine-stop-hyprland-vmon"
  runtime_script="$BIN_DIR/sunshine-hyprland-vmon-runtime.sh"
  mkdir -p "$BIN_DIR" || return 1
  if ! install -m 755 "$SCRIPT_DIR/modules/vmon/hyprland/start.sh" "$start_script" \
      || ! install -m 755 "$SCRIPT_DIR/modules/vmon/hyprland/stop.sh" "$stop_script" \
      || ! install -m 755 "$SCRIPT_DIR/modules/vmon/hyprland/runtime.sh" "$runtime_script"; then
    echo "${red}Could not install the Hyprland virtual-monitor hooks.${normal}" >&2
    return 1
  fi

  # Do not bake the session environment (HYPRLAND_INSTANCE_SIGNATURE,
  # WAYLAND_DISPLAY, ...) into apps.json: those values go stale after a reboot
  # or a compositor restart. The installed hooks resolve them at runtime.
  #
  # Sunshine runs prep-cmds through Boost.Process, which splits the command on
  # spaces outside double quotes (no shell, no backslash escapes), so paths are
  # wrapped in double quotes instead of printf %q.
  if [[ $MODE == flatpak ]]; then
    # flatpak-spawn only forwards explicit --env=VAR=VALUE pairs (a bare
    # --env=VAR is rejected) and the host command does not inherit the sandbox
    # environment, so the client geometry is expanded inside the sandbox:
    # Sunshine sets SUNSHINE_CLIENT_{WIDTH,HEIGHT,FPS} in the prep-cmd
    # environment and the sh -c wrapper turns them into --env=VAR=VALUE
    # arguments. Unset variables expand to empty values and the hook falls
    # back to its 1920x1080@60 defaults.
    do_cmd="sh -c \"flatpak-spawn --host --env=SUNSHINE_CLIENT_WIDTH=\${SUNSHINE_CLIENT_WIDTH} --env=SUNSHINE_CLIENT_HEIGHT=\${SUNSHINE_CLIENT_HEIGHT} --env=SUNSHINE_CLIENT_FPS=\${SUNSHINE_CLIENT_FPS} '$start_script'\""
    undo_cmd="flatpak-spawn --host \"$stop_script\""
  else
    do_cmd="\"$start_script\""
    undo_cmd="\"$stop_script\""
  fi

  vmon_write_app "$APP_CONF" "$app_name" "$do_cmd" "$undo_cmd" || return 1

  if ! hypr_vmon_prepare_config "$conf"; then
    vmon_remove_app "$APP_CONF" "$app_name"
    echo "${red}Could not configure capture=wlr and output_name in $conf.${normal}" >&2
    return 1
  fi

  # Runs after every service exit, so a crash that skips the undo hook still
  # brings the physical displays back. "-" keeps a failure from marking the
  # service as failed; it does nothing when no session is active.
  dropin="$HOME/.config/systemd/user/${UNIT}.d"
  if ! mkdir -p "$dropin" \
      || ! printf '[Service]\nExecStopPost=-"%s"\n' "$stop_script" > "$dropin/vmon-hyprland.conf"; then
    echo "${red}Could not write $dropin/vmon-hyprland.conf.${normal}" >&2
    return 1
  fi
  systemctl --user daemon-reload

  cat <<MSG

  ${bold}Hyprland virtual monitor configured (created on demand).${normal}
  The Sunshine app '$app_name' creates a headless output before capture and removes it
  after the session. Physical displays are disabled for the session and restored afterward.
  Capture method 'wlr' and output_name 'sunshine-vmon' were set.
  Restart Sunshine to load these settings.
MSG
}
