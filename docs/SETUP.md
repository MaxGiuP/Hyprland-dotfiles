# Setup, Recovery & Multi-Machine Guide

[Project overview](../README.md) · [Plugins](PLUGINS.md) · [Desktop controls](../DESKTOP.md) · [Installer](../install.sh) · [Capture script](../update.sh)

## Requirements

- **OS** — Arch Linux (or Arch-based distro) with a systemd user session.
- **Compositor & shell** — Hyprland 0.55+ (Lua config) and Quickshell.
- **Bootstrapping tools** — `git`, `bash`, `rsync`, `python3`, and optionally `yay` or `paru` for AUR packages.

All official Arch, AUR, and Python venv dependencies are tracked in:

- [`packages/arch-pacman.txt`](../packages/arch-pacman.txt) — 71 verified official Arch packages (Hyprland, PipeWire, Qt6, CMake/Ninja/Rust toolchain, CLI tools, fonts, `qt6-virtualkeyboard`).
- [`packages/arch-aur.txt`](../packages/arch-aur.txt) — `quickshell-git` (skipped if `qs`/`quickshell` is already installed), `matugen-bin`, `ttf-readex-pro`, `ttf-material-symbols-variable-git`, `ttf-space-grotesk`.
- [`packages/python-venv.txt`](../packages/python-venv.txt) — packages installed into `~/.local/state/quickshell/.venv`.

## Installation Modes

| Command | What it does |
| --- | --- |
| `./install.sh --bootstrap` | Installs `pacman` + AUR packages, creates the Python `.venv`, deploys dotfiles & helpers, compiles native Qt6/EGL & Rust binaries (`desktop-bridge`, `proc-manager`, `ii-settingsd`), seeds a default Material You `colors.json`, auto-detects & enables hardware plugins, and enables core systemd user units. |
| `./install.sh -n -y` | Dry-run preview — shows what would change without modifying any files. |
| `./install.sh` | Interactive config & helper install (prompts per folder). |
| `./install.sh --configs-only` | Copies dotfiles and `~/.local` helpers only (skips packages & native builds). |
| `./install.sh --with-settingsd` | Also builds and installs the native `ii-settingsd` Rust settings daemon. |
| `./install.sh --plugins a,b` | Explicitly enables the listed plugins instead of prompting for auto-detected ones. |
| `./install.sh --no-auto-plugins` | Skips hardware auto-detection during installation. |
| `./install.sh --overwrite-config` | Replaces an existing `~/.config/illogical-impulse/config.json` with the clean repo template. |

On a **fresh install**, `__HOME__` placeholders in `dotfiles/.config/illogical-impulse/config.json` are automatically replaced with your real `$HOME`, and a default Material You palette is written to `~/.local/state/quickshell/user/generated/colors.json` so every GTK, Qt, Hyprlock, and Quickshell surface renders properly on first boot.

On **existing installs**, `config.json`, `monitor_layout.lua`, `peripherals.lua`, `plugins.d/`, and `enabled-plugins.txt` are preserved automatically.

## ASUS ZenBook Duo (2021 / UX482) Setup

1. Run the standard bootstrap installer:
   ```bash
   ./install.sh --bootstrap
   ```
   `install.sh` automatically detects `UX482` / `eDP-1`+`eDP-2` and enables the `zenbook-duo` plugin.
2. Grant non-root write access to the `asus_screenpad` backlight:
   ```bash
   sudo usermod -aG video "$USER"
   ii-plugin enable zenbook-duo --with-system-overrides
   ```
   Log out and back in so the `video` group membership takes effect.
3. Optional custom touchscreen mapping — if your digitizer indices ever swap across kernel updates, create `~/.config/illogical-impulse/touch-map.json`:
   ```json
   {
     "ELAN9008:00 04F3:2D43": "eDP-1",
     "ELAN9008:01 04F3:2D44": "eDP-2"
   }
   ```
   Inspect exact device names with `hyprctl -j devices | jq '.touch[].name, .tablets[].name'`.
4. Test ScreenPad Plus controls:
   ```bash
   ii-zenbook-duo status
   ii-zenbook-duo toggle-screenpad    # or press XF86Launch6 / Super+Alt+P
   ii-zenbook-duo brightness down
   ii-zenbook-duo brightness up
   ```

## Verify After Login

Sign in to Hyprland and check that the compositor, workspace banks, and Quickshell are healthy:

```bash
hyprctl configerrors                  # should be empty
hyprctl workspacerules | head -n 40   # dynamic 10-workspace banks per active monitor
qs -c ii ipc call health ping         # should print: ok
systemctl --user status quickshell.service
journalctl --user -u quickshell.service -b -n 60
```

## Backups & Recovery

Replaced or deleted files are saved alongside each managed folder under `~/.config/<name>.bak.<timestamp>`. Previous dynamic wallpapers are moved into `~/Pictures/Wallpapers/dynamic-system/archive-<timestamp>/`.

## Multi-Machine Sync (`update.sh`)

To capture changes from your running desktop back into your clone without leaking machine-local state:

```bash
./update.sh -n -y                  # preview changes + portability check
./update.sh -s                     # sync only (review git diff before committing)
./update.sh --include-config-json  # also sanitize & update the default config.json template
```

`update.sh` automatically:

- Excludes machine-local files (`monitor_layout.lua`, `peripherals.lua`, `plugins.d/`, `enabled-plugins.txt`, `credentials/`, `target/`, caches, backups).
- Excludes plugin-owned files (`tv-home/`, `scripts/tv_mode/`, `50-combined-stereo.conf`, `50-desktop-hdmi.conf`, etc.).
- Normalizes auto-generated `$HOME` paths in GTK CSS headers and `hyprlock/colors.conf`.
- Runs a portability scan warning if any `/home/<user>/` path slipped into tracked files.

## Optional Integrations

- **KDE Wallet (KIO / Google Drive):** `sudo pacman -S --needed kwallet-pam`
- **USB automounting (`udiskie.service`):** `sudo pacman -S --needed udisks2 udiskie libappindicator libnotify python-yaml`
- **Flea & Omarchy apps:** see [`tools/omarchy-apps/README.md`](../tools/omarchy-apps/README.md).
