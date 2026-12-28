<h1 align="center"><img src="images/hyprland.svg" width="100%" alt="Hyprland dotfiles for Arch Linux and Quickshell"></h1>

<p align="center">
  <a href="https://github.com/MaxGiuP/Hyprland-dotfiles/actions/workflows/ci.yml"><img src="https://github.com/MaxGiuP/Hyprland-dotfiles/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/OS-Arch%20Linux-1793D1?logo=archlinux&logoColor=white" alt="Arch Linux">
  <img src="https://img.shields.io/badge/Hyprland-0.55%2B%20Lua-58E1FF?logo=wayland&logoColor=000" alt="Hyprland Lua">
  <img src="https://img.shields.io/badge/Shell-Quickshell%20Material%20You-A8C7FA" alt="Quickshell">
  <img src="https://img.shields.io/badge/Plugins-Modular%20ii--plugin-91D570" alt="Modular plugins">
</p>

<p align="center">
  <a href="#quick-install"><strong>Quick Install</strong></a> &middot;
  <a href="#asus-zenbook-duo-2021--ux482--multi-monitor"><strong>ZenBook Duo</strong></a> &middot;
  <a href="#modular-plugin-system"><strong>Plugins</strong></a> &middot;
  <a href="DESKTOP.md">Shortcuts</a> &middot;
  <a href="docs/SETUP.md">Setup Guide</a>
</p>

A portable, Material You **Hyprland 0.55+ (Lua)** and **Quickshell (`ii`)** desktop built on [end-4’s Illogical Impulse](https://github.com/end-4/dots-hyprland). Engineered to install **out of the box on any Arch Linux machine** — single-screen laptops, dual-screen touch laptops like the **2021 ASUS ZenBook Duo (`UX482`)**, and multi-monitor desktops — with hardware- and rig-specific features isolated as opt-in plugins.

<p align="center">
  <a href="images/sidebar/today.png"><img src="images/sidebar/today.png" width="32%" alt="Today with market charts, quick tasks, upcoming events and a focus timer"></a>
  <a href="images/sidebar/tasks.png"><img src="images/sidebar/tasks.png" width="32%" alt="Tasks sidebar with a Kanban board, activity and events"></a>
  <a href="images/sidebar/calculator.png"><img src="images/sidebar/calculator.png" width="32%" alt="Scientific calculator in the Tools sidebar"></a>
</p>
<p align="center"><sub>Sample tasks, events and market quotes &nbsp; · &nbsp; <a href="images/sidebar/board.png">Expanded board</a> &nbsp; · &nbsp; <a href="images/screenshot.png">Full desktop</a></sub></p>

## Highlights

- **Zero hardcoded machine assumptions** — no `/home/<user>` paths, no hardcoded `DP-1`/`HDMI-A-1`/`HDMI-A-2` monitor locks, and no forced system locale overrides.
- **One-command fresh-Arch bootstrap** — installs official & AUR packages, builds the Python `.venv`, compiles native Qt6/EGL and Rust helpers, seeds a default Material You palette, auto-detects hardware plugins, and enables user systemd units.
- **Automatic multi-monitor & dual-touchscreen support** — [`sync_monitors.py`](dotfiles/.config/hypr/hyprland/scripts/sync_monitors.py) dynamically assigns 10-workspace persistent banks and maps touchscreens/styluses to their physical outputs using native Hyprland Lua `hyprctl eval`.
- **Modular plugin architecture** — TV mode, desktop dual-HDMI audio, Mechlands M75 / RTL8821CU peripheral tweaks, encrypted disk backups, and personal integrations are cleanly extracted under [`plugins/`](plugins/) and toggled with `./ii-plugin`.

## Quick Install

### Fresh Arch Linux (recommended — full out-of-the-box setup)

```bash
git clone https://github.com/MaxGiuP/Hyprland-dotfiles.git
cd Hyprland-dotfiles
./install.sh --bootstrap
```

### Existing Arch desktop (preview first, or configs only)

```bash
git clone https://github.com/MaxGiuP/Hyprland-dotfiles.git
cd Hyprland-dotfiles
./install.sh -n -y            # dry-run: preview every change
./install.sh                  # interactive config & helper install
./install.sh --configs-only   # skip package & native build phases
```

> [!TIP]
> Existing `~/.config/illogical-impulse/config.json`, `monitor_layout.lua`, and `peripherals.lua` are **preserved automatically** on upgrades so your local hardware and display tweaks stay intact. Pass `--overwrite-config` only if you want to reset `config.json` to the clean portable template.

See the [Setup & Recovery Guide](docs/SETUP.md) for all flags, package lists, optional system overrides, and multi-machine syncing with `update.sh`.

## ASUS ZenBook Duo (2021 / UX482) & Multi-Monitor

Both core runtime and the auto-detected `zenbook-duo` plugin are ready for the 2021 ASUS ZenBook Duo out of the box:

- **Automatic vertical stacking** — when `eDP-1` and `eDP-2` are detected without a saved `monitor_layout.lua`, `sync_monitors.py` stacks `eDP-2` (ScreenPad Plus, `1920×515`) directly below `eDP-1` (`1920×1080`) using native Hyprland Lua `hl.monitor(...)`.
- **Dual I2C touchscreen & stylus mapping** — binds each ELAN digitizer and stylus to its matching panel automatically (customizable via `~/.config/illogical-impulse/touch-map.json`).
- **Independent ScreenPad Plus brightness** — `Brightness.qml` uses the primary sysfs backlight for `eDP-1` and `asus_screenpad` (or `asus::screenpad`) for `eDP-2`, while falling back to software dimming for external non-DDC monitors.
- **One-tap ScreenPad Plus toggle** — `XF86Launch6` or <kbd>Super</kbd> + <kbd>Alt</kbd> + <kbd>P</kbd> enables/disables `eDP-2` via `ii-zenbook-duo toggle-screenpad` to save battery and dynamically re-syncs workspaces and touch mapping.
- **On-screen keyboard ready** — `qt6-virtualkeyboard` is included in `packages/arch-pacman.txt` and Quickshell ships a built-in touch OSK toggle.

On **ASUS ZenBook Duo**, run `./install.sh --bootstrap` and then enable the udev rule for non-root ScreenPad brightness control:

```bash
sudo usermod -aG video "$USER"
ii-plugin enable zenbook-duo --with-system-overrides
```

## Modular Plugin System

Hardware- and rig-specific features live under [`plugins/`](plugins/) instead of polluting the core desktop. Manage them anytime with `ii-plugin`:

```bash
ii-plugin list                  # list all plugins, descriptions, and status
ii-plugin detect                # show plugins auto-detected for this machine
ii-plugin enable <id>           # deploy overlay files, Lua rules, and units
ii-plugin disable <id>          # cleanly remove plugin files and disable units
```

| Plugin | Auto-detect | Purpose |
| --- | --- | --- |
| [`zenbook-duo`](plugins/zenbook-duo) | `UX482` / `eDP-1`+`eDP-2` | Dual-panel stacking helper, `XF86Launch6`/`Super+Alt+P` ScreenPad toggle, `asus_screenpad` brightness & udev rule |
| [`tv-mode`](plugins/tv-mode) | — | Big-screen Quickshell TV launcher (`tv-home`), HDMI window router, controller daemon, `Super+Shift+G` |
| [`desktop-dual-hdmi-audio`](plugins/desktop-dual-hdmi-audio) | — | PipeWire combined stereo sink & WirePlumber Pro Audio rule for desktop dual-HDMI GPUs |
| [`desktop-peripherals`](plugins/desktop-peripherals) | — | `input-remapper` autoload, Mechlands M75 preset helper, RTL8821CU Bluetooth udev rule |
| [`encrypted-volume-backup`](plugins/encrypted-volume-backup) | — | Restic encrypted daily backup helper & timer for an external UUID-pinned `Volume` disk |
| [`personal-integrations`](plugins/personal-integrations) | — | Hermes wallpaper palette sync, QuickMail launcher & build tmpfiles, isolated `agent-desktop` unit |

Read the full [Plugin Guide](docs/PLUGINS.md) to author your own plugins.

## Core Shortcuts

| Keys | Action |
| --- | --- |
| <kbd>Super</kbd> + <kbd>A</kbd> | Toggle the left sidebar on the last page you used |
| <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>A</kbd> | Switch between compact and expanded sidebar |
| <kbd>Super</kbd> + <kbd>Alt</kbd> + <kbd>A</kbd> | Pin or unpin the left sidebar |
| <kbd>Super</kbd> + <kbd>N</kbd> | Open quick settings and notifications |
| <kbd>Super</kbd> + <kbd>I</kbd> | Open desktop settings |
| <kbd>Super</kbd> + <kbd>/</kbd> | Show the shortcut cheatsheet |
| <kbd>Super</kbd> + <kbd>Alt</kbd> + <kbd>P</kbd> | Toggle ScreenPad Plus *(when `zenbook-duo` plugin is enabled)* |
| <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>G</kbd> | Launch TV Mode *(when `tv-mode` plugin is enabled)* |

## Repository Structure

| Path | Description |
| --- | --- |
| [`install.sh`](install.sh) | Full fresh-Arch bootstrap & portable dotfiles installer |
| [`update.sh`](update.sh) | Safe capture script (`~/.config` → repo) with auto-sanitization & portability check |
| [`ii-plugin`](ii-plugin) | CLI plugin manager (`list`, `detect`, `status`, `enable`, `disable`) |
| [`packages/`](packages) | Curated Arch `pacman`, AUR, and Python `.venv` manifests |
| [`plugins/`](plugins) | Optional hardware- and rig-specific feature plugins |
| [`dotfiles/.config/hypr`](dotfiles/.config/hypr) | Hyprland 0.55+ Lua configuration, dynamic monitor sync & scripts |
| [`dotfiles/.config/quickshell/ii`](dotfiles/.config/quickshell/ii) | Quickshell Material You shell, sidebars, settings, and native plugins |
| [`tests/`](tests) | Automated portability, plugin, monitor-sync, and clean-`$HOME` install tests |

The shell adapts icons, networking, and brightness controls from [Caelestia Shell](https://github.com/caelestia-dots/shell). See [DESKTOP.md](DESKTOP.md) for day-to-day desktop controls.
