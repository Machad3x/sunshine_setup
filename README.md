> **Note:** This project was vibe-coded with AI assistance.

# Sunshine Setup Script

Automated installation and configuration script for [Sunshine](https://github.com/LizardByte/Sunshine) (self-hosted game stream host) and virtual monitor setup for KDE Plasma and Hyprland (Wayland).

Ported and enhanced from the Bazzite `setup-sunshine` ujust recipe and virtual monitor automation scripts.

[Changelog](./CHANGELOG.md)

---

## 🚀 Features

- **Multi-distro Native Support**:
  - **Fedora**: Installed via COPR (`lizardbyte/stable`).
  - **Arch Linux**: Installed via AUR (`sunshine-bin`) using `yay` or `paru`.
  - **CachyOS**: Installed via official repositories (`pacman -S sunshine`).
  - **Ubuntu / Debian**: Automatically fetches and installs compatible upstream `.deb` releases.
- **Immutable System Protection**:
  - Full support for **Fedora Silverblue**, **Kinoite**, **Bazzite**, **Bluefin**, **Aurora**, **openSUSE MicroOS**/**uCore**, **SteamOS/Steam Deck**, **Sericea**, **Onyx**, HoloISO, `bootc`, and other immutable variants.
  - Native package manager execution (`dnf`, `pacman`, `apt`) is **strictly prevented** on immutable systems.
  - Automatic fallback to **Flatpak** installation.
- **Flexible Flatpak Installation**:
  - Supports installing Sunshine via Flatpak with custom scope selection: `--system` (global) or `--user` (per-user).
- **Virtual Monitor Integration**:
  - Separate KDE and Hyprland backends, selected from the active desktop session.
  - KDE provisions its display using `krfb-virtualmonitor` and `kscreen-doctor`.
  - Hyprland creates a headless output with `hyprctl` only for the Sunshine app session, then removes it after capture ends.
  - Hyprland temporarily disables physical displays during capture, confirms they are inactive, and restores their previous mode, position, scale, and transform when the session ends.
  - Lifecycle hooks for both backends are maintained as standalone scripts (installed under `~/.local/bin`), and the start hooks roll back a newly created monitor/output when startup fails.
  - Both backends match the client resolution and frame rate (SUNSHINE_CLIENT_WIDTH / HEIGHT / FPS) when their virtual-monitor Sunshine app is launched; the Hyprland backend configures Sunshine for `wlr` capture.
- **Troubleshooting & Utility Actions**:
  - **Error 503 Fix**: Adds `KWIN_WAYLAND_NO_PERMISSION_CHECKS=1` in a dedicated environment file; `503-reset` removes the setting. It works up to Plasma 6.7 only (KWin 6.8 removed the variable) and turns off KWin's permission checks for **every** app in the session, so update Sunshine first.
  - **Firewall Setup**: Automatically detects `firewalld` or `ufw` and opens necessary network ports for streaming and mDNS discovery, optionally restricted to an IPv4/IPv6 CIDR.
  - **Keyboard Language**: Sunshine has no keyboard-layout setting — the characters typed by a client follow the host's session keyboard layout, and `locale` only translates the Web UI. The Keyboard menu detects your configured layout (KDE `kxkbrc`, GNOME, `/etc/default/keyboard`, `/etc/vconsole.conf`, Hyprland), warns when the session uses a different one (the usual cause of "the keyboard is always US"), fixes it on KDE Plasma, and syncs Sunshine's `locale` to match (or lets you pick either by hand).
  - **Cleanup**: `cleanup` removes the virtual monitor, the Error 503 setting, and the systemd drop-ins this script created. Sunshine itself and its settings are kept.

---

## 🐧 Supported Distributions

| Distribution Type | Supported Systems / Distros | Allowed Installation Method |
| :--- | :--- | :--- |
| **Traditional Systems** | Fedora, Arch Linux, CachyOS, Ubuntu, Debian 13 (trixie) | Native Package **or** Flatpak |
| **Flatpak Only** | All other Debian releases (12 and earlier, 14+) | Flatpak (`--system` / `--user`) |
| **Immutable / Atomic** | Bazzite, Silverblue, Kinoite, SteamOS, Bluefin, Aurora, openSUSE MicroOS | **Flatpak Only** (`--system` / `--user`) |
| **Unsupported Distributions** | Other distributions not recognized by `ID` or `ID_LIKE` | Flatpak only, best-effort; failures are possible |

The installer reads `/etc/os-release`: it prefers the exact distribution `ID`, then checks `ID_LIKE` from left to right and uses the first supported family. Unknown IDs are not matched by substring. On an unrecognized distribution, the script continues with a warning, offers system-wide and per-user Flatpak installation, and blocks native installation. Flatpak must be installed manually if it is not already available; package installation and other distro-specific integrations are not guaranteed. The virtual monitor still works with Flatpak Sunshine as long as its host packages are installed manually (`krfb`, `libkscreen`, `jq` for KDE; `jq`, `util-linux` for Hyprland). The warning also lists desktop-specific features available for the detected KDE Plasma or Hyprland session. Only Debian 13 (trixie) supports native installation; other Debian releases use Flatpak. Immutable status is detected from the distribution ID and system tooling; native package installation is disabled on detected immutable systems.

---

## 🛠️ System Requirements

### General Requirements
- **Standard User**: Run the script as a regular non-root user (avoid `sudo bash ...`). The script prompts for elevated privileges (`sudo`) only when strictly required.

### Virtual Monitor Requirements (Option 2)
- **Desktop Environment**: KDE Plasma (Wayland) or Hyprland (Wayland).
- **Required Packages**:
  - `jq`
- **KDE**: `krfb-virtualmonitor` (provided by `krfb`) and `kscreen-doctor` (provided by `libkscreen` on Fedora/Arch, `libkscreen-bin` on Debian/Ubuntu).
- **Hyprland**: `hyprctl` (provided by Hyprland — the current `hyprctl eval` / `hl.monitor` API is required: Hyprland 0.55 or newer running a Lua config) and `flock` (provided by `util-linux`); run setup from an active Hyprland session.
- **Unrecognized distributions**: host packages required by the virtual monitor must be installed manually with the distro's package manager. KDE requires `krfb`, `libkscreen`, and `jq`; Hyprland requires `jq` and `util-linux` (and an active Hyprland session).
- *Immutable Systems Note*: The virtual-monitor tools must be available on the host. For KDE, install `krfb`, `libkscreen`, and `jq`; for Hyprland, install `jq` (`hyprctl` comes with Hyprland and `flock` with `util-linux`). On rpm-ostree systems:
  ```bash
  rpm-ostree install krfb libkscreen jq
  sudo systemctl reboot
  ```
  For Hyprland on rpm-ostree, use `rpm-ostree install jq util-linux`. On openSUSE MicroOS, use `transactional-update pkg install krfb libkscreen jq` for KDE or `transactional-update pkg install jq util-linux` for Hyprland, then reboot.

---

## 📋 Installation & Usage

Make the script executable before running:

```bash
chmod +x sunshine-setup.sh
```

### 1. Interactive Mode
Run the script without arguments to open the interactive selection menu:

```bash
./sunshine-setup.sh
```

### 2. Direct Command Usage (CLI)

| Command | Description |
| :--- | :--- |
| `./sunshine-setup.sh install` | Interactive installation prompt. |
| `./sunshine-setup.sh install --flatpak-system` | Force Flatpak installation (system-wide / `--system`; `--flatpak` is an alias). |
| `./sunshine-setup.sh install --flatpak-user` | Force Flatpak installation (Per-user / `--user`). |
| `./sunshine-setup.sh install --native` | Force native package installation (Blocked on immutable systems). |
| `./sunshine-setup.sh virtual-monitor` | Open the Virtual Monitor menu to add or remove its configuration. |
| `./sunshine-setup.sh vmon` | Add/configure the virtual monitor for the active KDE Plasma or Hyprland session. |
| `./sunshine-setup.sh remove` | Remove the virtual monitor configuration directly. |
| `./sunshine-setup.sh fixes` | Open the Error 503 menu to apply or revert the fix. |
| `./sunshine-setup.sh 503` | Apply the Error 503 fix directly. |
| `./sunshine-setup.sh 503-reset` | Revert the Error 503 fix directly. |
| `./sunshine-setup.sh keyboard` | Open the Keyboard language menu (detect layout, fix session layout, sync Sunshine's `locale`). |
| `./sunshine-setup.sh keyboard-apply` | Apply the detected keyboard layout and matching UI locale without prompting. |
| `./sunshine-setup.sh keyboard-locale <locale>` | Set Sunshine's UI `locale` in `sunshine.conf` (e.g. `pt_BR`); `kb`/`kb-apply`/`kb-locale` are aliases. |
| `./sunshine-setup.sh firewall` | Configure firewall rules for `firewalld` or `ufw`. |
| `./sunshine-setup.sh cleanup` | Remove everything this script configured (Sunshine stays installed). |
| `./sunshine-setup.sh service [--native\|--flatpak]` | Open the Sunshine service control menu (the scope flag skips mode detection). |
| `./sunshine-setup.sh start\|stop\|restart\|enable\|disable\|status\|logs\|follow [--native\|--flatpak]` | Control or inspect the Sunshine user service. |
| `./sunshine-setup.sh repair [--native|--flatpak]` | Repair Sunshine service startup configuration. |
| `./sunshine-setup.sh --help` | Display script usage notes and options. |
| `./sunshine-setup.sh --version` | Display the script version. |

The interactive menu groups related actions under **Virtual Monitor** (add/remove), **Error 503 Fixes** (apply/revert), and **Keyboard language** (detect/choose layout, choose UI locale). Virtual-monitor backends are organized under `modules/vmon/kde/` and `modules/vmon/hyprland/`; the shared dispatcher is `modules/vmon/dispatch.sh`.

---

## 🖥️ Virtual Monitor Setup Instructions

To enable dynamic virtual resolution streaming with Moonlight:

1. Run the setup from the desktop session you want to use:
   ```bash
   ./sunshine-setup.sh vmon
   ```
2. Open the Sunshine Web UI in your browser: `https://localhost:47990`
3. Navigate to **Configuration > Audio/Video**.
4. For **KDE Plasma**, set **Capture Method** to **`KWin Screencast`**.
   For **Hyprland**, setup selects **`wlr`** capture and configures a headless output created when the Sunshine app starts.
5. Save changes and restart the Sunshine service so it reloads its configuration:
   - **For Flatpak**: `systemctl --user restart app-dev.lizardbyte.app.Sunshine`
   - **For Native**: `./sunshine-setup.sh restart --native`
6. In Moonlight, launch the Sunshine app **Virtual Monitor** (KDE) or **Virtual Monitor (Hyprland)**. The monitor lifecycle hooks run for this app; launching another Sunshine app does not run them.

The KDE backend remembers enabled physical displays and restores them when the virtual-monitor app session ends. Frame rates other than 60 Hz need Plasma 6.6 or newer. During a session `krfb` also listens for VNC connections on TCP 5905-5909 on every interface, with a random password that other local users can read in the process list; keep those ports closed. The Hyprland backend creates the named headless output for the app's capture session, configures its mode from Moonlight's requested resolution and frame rate, temporarily disables physical displays, verifies each is inactive before capture continues, and restores their previous mode, position, scale, and transform when the session ends. It removes only an output it created. Its standalone start hook rolls back an output created during an unsuccessful startup. On both backends a systemd `ExecStopPost` hook restores the displays if Sunshine crashes. Removing the configuration restores the previous `capture` and `output_name` settings.

The Hyprland backend must be configured from an active Hyprland session. Its configuration can be removed later from any supported desktop session; removal detects which backend is configured.

---

## 🧪 Tests

Run the portable test suite with Bash and `jq` installed:

```bash
bash tests/run.sh
```

The suite covers distro and desktop selection, CIDR validation, service and Error 503 helpers, and native/Flatpak Hyprland and KDE hook behavior using stateful test doubles. `tests/run.sh` also runs `tests/cli-smoke.sh` (end-to-end checks of the real script in a sandboxed HOME) when not running as root. CI additionally lints every script with ShellCheck and re-runs the suite in bash 4.4 and 5.0 containers. It does not replace testing capture and headless outputs in a live Hyprland session.

---

## 🛡️ Firewall Configuration

Sunshine requires specific ports to operate. Run the standalone firewall helper to automatically detect your active firewall and apply rules:

```bash
./sunshine-setup.sh firewall
```

**Configured Ports:**
- **TCP**: `47984`, `47989`, `48010` (Optional: `47990` for Web UI access over LAN)
- **UDP**: `47998`, `47999`, `48000`, `48002`
- **mDNS**: `5353/udp` (for automatic Moonlight network discovery)

The firewall setup asks whether to limit rules to a source CIDR (for example `192.168.1.0/24` or `fd00::/64`). Leave the input blank to keep the rules open to any source. Exposing the Web UI port is separately optional. Existing unrestricted rules are not removed, so check the current firewall rules before relying on a new CIDR restriction.

---

## 📄 License

Distributed under the MIT License. Feel free to modify and adapt for custom system images or distribution post-install routines.