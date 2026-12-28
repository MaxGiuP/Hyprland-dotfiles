# Modular Plugin System (`ii-plugin`)

[Project overview](../README.md) · [Setup guide](SETUP.md) · [Plugin CLI](../ii-plugin) · [Plugins directory](../plugins)

Hardware-specific, rig-specific, and personal features are kept **outside** the core desktop config under [`plugins/<id>/`](../plugins/). This guarantees the base repository installs cleanly on any Arch Linux machine while letting each machine opt in to the extras it needs.

## Commands

```bash
ii-plugin list                           # list every plugin, description, auto-detect match, and status
ii-plugin detect                         # print plugin IDs auto-detected for the current hardware
ii-plugin status                         # show currently enabled plugins
ii-plugin enable <id> [<id>...]          # build Cargo bins (if any), copy overlays & Lua rules, enable units
ii-plugin enable <id> --with-system-overrides   # also install /etc or /usr overrides via sudo
ii-plugin enable <id> --skip-build       # skip Cargo builds (useful if binaries are already built)
ii-plugin disable <id> [<id>...]         # disable units, remove plugins.d files & plugin-owned overlays
```

## How It Works

1. Active plugin IDs are stored one per line in `~/.config/illogical-impulse/enabled-plugins.txt` (gitignored, machine-local).
2. `dotfiles/.config/hypr/hyprland.lua` reads `enabled-plugins.txt` at startup and loads:
   - `~/.config/hypr/hyprland/plugins.d/<id>.binds.lua` inside the `global` submap (for keybinds).
   - `~/.config/hypr/hyprland/plugins.d/<id>.lua` after core rules (for autostart, monitor rules, and window rules).
3. When a plugin is enabled, its `files/` tree is overlaid into `$HOME` and recorded under `~/.local/state/ii-plugins/<id>.files.json`. Running `ii-plugin disable <id>` removes **only** those plugin-owned files and prunes empty plugin subdirectories.
4. `system-health.sh` checks `quickshell.service`, `kdeconnect-bridge.service`, and `kdeconnect-cursor-sync.service` by default, and dynamically includes `tv-mode-daemon.service` only when `tv-mode` is enabled or installed.

## Bundled Plugins

### `zenbook-duo` *(auto-detected)*
- Matches DMI product/board strings containing `UX482` / `ZenBook Duo` / `UX481` / `UX582` / `UX8402`, or both `eDP-1` and `eDP-2` under `/sys/class/drm`.
- Installs `~/.local/bin/ii-zenbook-duo` (`sync`, `toggle-screenpad`, `brightness up|down|set N%`, `status`).
- Adds `XF86Launch6` and `Super+Alt+P` keybinds to toggle `eDP-2` (ScreenPad Plus) using native Hyprland Lua `hyprctl eval`.
- Ships `system-overrides/etc/udev/rules.d/90-asus-screenpad-backlight.rules` for non-root `asus_screenpad` / `asus::screenpad` brightness control.

### `tv-mode`
- Big-screen Quickshell TV launcher (`~/.config/quickshell/tv-home`), window-routing scripts (`~/.config/hypr/hyprland/scripts/tv_mode/`), `tv-home.service`, and `tv-mode-daemon.service`.
- Builds `tv-home` and `tv-mode-daemon` from `dotfiles/.config/hypr/hyprland/rust/desktop-bridge/Cargo.toml`.
- Adds opaque window rules for `special:tv`, `special:tv-app`, and workspace `21`, optional `HDMI-A-2` output rule, and the `Super+Shift+G` launch shortcut.

### `desktop-dual-hdmi-audio`
- PipeWire combined stereo sink (`50-combined-stereo.conf`) and WirePlumber Pro Audio rule (`50-desktop-hdmi.conf`) targeting dual NVIDIA HDMI outputs (`pci-0000_01_00.1`).

### `desktop-peripherals`
- `input-remapper.service` autoload unit and autostart hook, Mechlands M75 preset launcher script, and the `81-disable-rtl8821cu-bt.rules` udev override.

### `encrypted-volume-backup`
- Restic daily encrypted backup helper (`~/.local/bin/ii-volume-backup`) and `ii-volume-backup.{service,timer}` for an external UUID-pinned `Volume` disk.

### `personal-integrations`
- Hermes wallpaper palette sync (`hermes-wallpaper-theme.{path,service,py}`), `agent-desktop.service`, QuickMail desktop entry, and QuickMail build tmpfiles cleanup rules.

## Authoring a New Plugin

Create `plugins/<your-id>/plugin.json`:

```json
{
  "id": "my-plugin",
  "name": "My Hardware Plugin",
  "description": "Short one-line summary.",
  "category": "hardware-profile",
  "default_enabled": false,
  "auto_detect": "none",
  "systemd_units": [],
  "start_on_enable": false,
  "cargo_bins": []
}
```

Optionally add:
- `files/` — any files mirrored relative to `$HOME` (e.g. `files/.local/bin/my-helper`, `files/.config/systemd/user/my.service`).
- `hypr.lua` — Hyprland Lua code run after core modules.
- `hypr.binds.lua` — Hyprland Lua keybinds loaded inside the `global` submap.
- `system-overrides/` — root-owned files (e.g. `etc/udev/rules.d/...`), installed only when the user passes `--with-system-overrides`.
