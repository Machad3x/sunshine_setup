# Changelog

## [3.5.0] - 2026-12-27

Run `vmon` again to update the installed virtual-monitor hooks.

### Fixed
- Installing from the menu now enables and starts the service; a stale "not installed" cache made it skip that step.
- A failed `.deb` download no longer disables a working Flatpak or reports success.
- Hyprland: physical displays are restored after Sunshine crashes. The session counter that kept them off is gone, and an `ExecStopPost` hook restores them right away.
- KDE: the virtual monitor works on Plasma before 6.6 (at 60 Hz), the client frame rate is really selected on newer versions, and the first start after a crash no longer fails.
- KDE: applying a keyboard layout keeps the other layouts and variants, and `kxkbrc` is detected through its real `Use` key.
- The layout picker uses valid XKB names for Swedish, Japanese, Korean and Chinese.
- The UI locale of a never-started Flatpak goes to the Flatpak config; `keyboard-apply` never prompts.
- Native and Flatpak units with the same name no longer hide each other.
- `repair` keeps `cap_sys_nice`, no longer records SSH session values, and no longer doubles the 5-second startup delay.
- The Error 503 fix is refused on Plasma 6.8+, where KWin ignores it, and explains its security cost elsewhere.
- A disabled `ufw` is no longer reported as active; IPv6 CIDRs ending in a single colon are rejected.
- Setting up a virtual monitor before Sunshine's first start no longer costs the user the default apps.

### Added
- `cleanup` command, which reverts everything this script configured.
- SHA-256 verification of the downloaded `.deb`.
- Hyprland setup checks that the Lua API is available.
- Plain output without color codes for pipes and `NO_COLOR`.

### Changed
- KDE hooks no longer rewrite `output_name`: Sunshine only reads it at startup.
- KDE setup asks for sudo only when a tool is missing, and warns that krfb listens on the network.

## [3.4.2] - 2026-12-21

### Fixed
- The Flatpak virtual-monitor prep-cmd never ran: it passed bare `--env=VAR` flags, which `flatpak-spawn` rejects ("Invalid env format"), so Sunshine aborted the app launch. The Flatpak prep-cmd is now wrapped in `sh -c` and expands `SUNSHINE_CLIENT_{WIDTH,HEIGHT,FPS}` — which Sunshine sets in the prep-cmd environment per client — into explicit `--env=VAR=VALUE` arguments inside the sandbox, the only form `flatpak-spawn` forwards to the host; unset variables expand to empty values and the hooks fall back to their 1920x1080@60 defaults.
- Prep-cmd paths are no longer quoted with `printf %q`: Sunshine tokenizes prep-cmds with Boost.Process `build_args()`, which splits on spaces outside double quotes and does not understand backslash escapes, so a `$HOME` containing spaces broke the generated command. Paths are now double-quoted (single-quoted inside the `sh -c` wrapper), which both tokenizers accept.
- The test `flatpak-spawn` doubles reject `--env` without a value like the real tool, and the lifecycle tests execute the generated prep-cmds through a faithful `build_args()` reimplementation (`tests/boost-args.sh`) under a `$HOME` containing spaces, so regressions in either quoting layer now fail the suite instead of being masked by `bash -c` in the tests.

## [3.4.1] - 2026-11-05

### Changed
- The Keyboard menu's ABNT2-specific warning is now a general note shown for any non-US host layout: Sunshine converts client keys through a fixed table of US-layout positions, so extra/layout-specific keys (e.g. ABNT2's dedicated `/ ?`, JIS or ISO additions) may still be missing or shifted even with a correct session layout; layout alternatives (AltGr levels, dead keys) usually work, and the note is skipped on US layouts.

## [3.4.0] - 2026-11-05

### Added
- Keyboard language menu (`keyboard`/`kb`, `keyboard-apply`/`kb-apply`, `keyboard-locale <locale>`/`kb-locale`): modern Sunshine has no keyboard-layout option — typed characters follow the host's session layout and `locale` only translates the Web UI. The new module detects the configured keyboard layout (KDE `kxkbrc`, GNOME input sources, `/etc/default/keyboard`, `/etc/vconsole.conf` console keymaps, Hyprland `kb_layout`), shows it next to the live session layout and warns on mismatches (e.g. system says `br` while KDE defaults to `us`), rewrites KDE's `kxkbrc` through `kwriteconfig` (or refuses to touch an existing file without it), and syncs `locale = …` in every `sunshine.conf` (native and Flatpak) with comment/setting-preserving rewrites that also merge duplicate assignments, the first of which is the only one Sunshine honors. An active Sunshine service is offered for restart; the CLI never blocks on prompts.
- KDE/Wayland session layouts are read from KWin over D-Bus (`org.kde.KWin /Layouts org.kde.KeyboardLayouts`) because `setxkbmap` only mirrors XWayland, which KWin may keep on its US default while Wayland devices type with the configured layout (verified live: D-Bus said `br`, `setxkbmap` said `us`). The Keyboard menu also prints the ABNT2 note: the dedicated `/ ?` key (`VK_ABNT_C1`) is dropped by Moonlight for Windows and unmapped in Sunshine's Linux backend — AltGr+Q / AltGr+W produce `/` and `?` on the ABNT2 layout.

## [3.3.0] - 2026-11-04

### Changed
- The Hyprland backend targets the current compositor only: monitor configuration now goes exclusively through `hyprctl eval` / `hl.monitor`. The `hyprctl keyword monitor` fallback was removed — on Hyprland 0.55+ with the Lua config it errors or silently no-ops, so it could no longer serve as a safety net.
- The migration from the pre-3.1 lifecycle state files (`references`/`owned`) was dropped; the runtime state is the `state` file only, and the final cleanup also unlinks the `lock` file so the state directory can be removed.

### Fixed
- Disabling and restoring physical outputs on Lua-configured Hyprland (0.55/0.56) now reliably works, because the keyword path that silently no-oped there is gone.

### Added
- The Hyprland test double has no `keyword` branch anymore, so any regression that reintroduces a keyword call fails the suite loudly; new coverage for configure-failure rollback with a custom client FPS.

## [3.2.0] - 2026-11-04

### Fixed
- The script now fails with a clear message when `/etc/os-release` is missing or unreadable instead of aborting on the `source` command.
- The Error 503 fix reports a clear error when its environment file cannot be written instead of aborting without a message.
- Firewall setup now applies every remaining rule when one `firewall-cmd`/`ufw` call fails, prints a failure summary and exits non-zero instead of dying mid-loop.
- Flatpak installation no longer creates an empty `sunshine.conf` when Sunshine never started; it polls for 10 s (0.5 s interval) and tells the user to start Sunshine before configuring a virtual monitor.
- The KDE virtual-monitor drop-in quotes the `ExecStopPost` path, so a `$HOME` containing spaces no longer breaks the systemd unit.
- `install` rejects unknown flags with exit code 2 instead of silently opening the interactive menu; `service --native` / `service --flatpak` now honor the scope and skip mode detection.
- Ubuntu release detection: use a well-formed `VERSION_ID` directly, map the missing codenames (24.10 oracular, 26.04 resolute, 26.10 stonking) and add 25.04/25.10 to the `.deb` fallback chain.
- Without `jq`, parsing the latest release tag no longer requires GNU grep PCRE support.
- Removal no longer rewrites `apps.json` or prints "Entry removed" when no virtual-monitor entry existed (both backends).
- The script bootstrap no longer depends on `dirname` being in `PATH`.

### Changed
- The Virtual Monitor menu distinguishes "not configured" from "cannot check" when `jq` is not installed.
- "Sunshine is not installed" guidance now names the equivalent CLI command, so it is correct for direct actions (`service`, `repair`, `vmon`) as well as for the menu.
- The Hyprland `flock` error now names the `util-linux` package that provides it.
- KDE virtual-monitor hooks are now standalone files under `modules/vmon/kde/` installed with `install -m`, mirroring the Hyprland backend and bringing them under ShellCheck/CI; previously they were embedded heredocs.
- The VNC password passed to `krfb-virtualmonitor` is exactly 8 characters, matching the protocol limit instead of a longer value krfb truncates.
- Native and Flatpak startup repair share one implementation (`apply_startup_fix`), and the service menu reuses `choose()` (which fixes leading-zero choices like `08`).
- `debian_native_ok` expresses its documented rule as a single test, and `native_unit` no longer probes system paths for Flatpak-generated units (dead code; behavior unchanged).
- Shared helpers moved to `modules/common.sh` (`apps_conf_paths`, `vmon_write_app`, `vmon_remove_app`, `ubuntu_version`, `choose`, `ask_yes_no`); install detection is cached per run and invalidated by the installers; hook/poll loops no longer spawn `seq`.

### Added
- `tests/cli-smoke.sh`: end-to-end CLI suite that runs the real script in a sandboxed HOME with controlled PATHs and a `bwrap`-isolated `/etc`; `tests/run.sh` invokes it when not running as root.
- Unit coverage for the Ubuntu release mapping, Error 503 refusal/legacy reset, unwritable-directory protection, service scope selection, the unknown install flag, the native-install guard, and hook file modes/permissions.
- CI now also runs the test suite in bash 4.4 and 5.0 container jobs.

## [3.1.1] - 2026-11-04

### Fixed
- CIDR validation now rejects trailing dots and leading zeros (`1.2.3.4./24`, `010.1.1.1/24`, `1.2.3.4/024`), which were forwarded to `firewalld`/`ufw` as-is.
- The service menu no longer raises a bash arithmetic error when a choice with a leading zero (for example `08`) is entered.
- `install --native` now fails with a clear message on distributions without a native method instead of falsely reporting a successful installation.
- The Hyprland virtual-monitor backend keeps `apps.json` file permissions when updating its app entry and registers temporary files for cleanup on interruption.

### Added
- Regression tests for the stricter CIDR forms, leading-zero menu input, the native-install guard and the Hyprland `apps.json` permission preservation.

## [3.1.0] - 2026-11-04

### Fixed
- KDE virtual-monitor setup now works on unsupported distributions when the host tools are installed and Sunshine is provided by Flatpak.
- Virtual-monitor removal no longer fails when `apps.json` is valid but has no `apps` key.
- KDE and Hyprland hooks no longer store stale session variables (`HYPRLAND_INSTANCE_SIGNATURE`, `WAYLAND_DISPLAY`, ...) in `apps.json`; they are resolved at runtime.
- `native_unit` no longer mistakes the Flatpak unit in `~/.config/systemd/user` for a native installation.
- The unsupported-distribution warning is no longer printed twice in the interactive install flow.
- The unsupported-distribution warning now lists the host packages required by the virtual monitor and states that they are not installed automatically.
- The firewall detector no longer requests sudo to probe ufw when firewalld is already active.
- Downloaded `.deb` files are validated with `dpkg-deb` before installation.

### Changed
- Virtual-monitor helper scripts are installed in `~/.local/bin` instead of `/usr/local/bin`, which also works on immutable systems and matches the Hyprland backend.
- Flatpak hooks forward client geometry with `--env=VAR` pass-through; the KDE hook resolves Wayland/DBus values at runtime.
- Flatpak installation hints now distinguish `rpm-ostree`, `transactional-update` and generic package managers.
- The KDE virtual-monitor backend now requires an explicit Wayland session.

### Added
- KDE virtual-monitor regression tests (`tests/kde.sh`).
- CI workflow running bash syntax checks, ShellCheck and the test suite.

## [3.0.2] - 2026-11-04

### Fixed
- Fixed KDE virtual-monitor startup on KScreen versions that report a connected virtual output with `enabled: null`.
- Improved the startup error message when the virtual output is missing or disconnected.

## [3.0.1] - 2026-11-03

### Fixed
- Allowed Flatpak installation on unsupported distributions while keeping native package installation disabled.

## [3.0.0] - 2026-11-03

### Added
- Added a Hyprland virtual-monitor backend alongside the KDE Plasma backend.
- Added runtime creation and cleanup of Hyprland headless outputs and restoration of physical display configuration.
- Added support for Flatpak installations on immutable systems.

### Changed
- Organized the KDE and Hyprland virtual-monitor implementations into separate backends.
