# Hyprland-dotfiles

[Desktop controls, gaming settings and recovery](DESKTOP.md)

Personal Hyprland desktop config — Quickshell bar, Illogical-Impulse theming, and all supporting tools.

## What's included

| Config | Purpose |
|--------|---------|
| `hypr` | Hyprland compositor, keybinds, rules, shaders, hyprlock, hypridle |
| `quickshell` | Status bar and desktop widgets (Caelestia + II themes) |
| `illogical-impulse` | Illogical-Impulse theme engine |
| `rofi` | App launcher |
| `kitty` | Terminal emulator |
| `foot` | Terminal emulator (fallback) |
| `dunst` | Notification daemon |
| `wlogout` | Logout/power screen |
| `swaylock` | Screen locker |
| `swaync` | Notification centre |
| `gtk-3.0` / `gtk-4.0` | GTK theming |
| `Kvantum` | Qt theming |
| `nwg-look` | GTK theme switcher settings |
| `fish` | Fish shell config |
| `pipewire` | Native Combined Sound virtual output |
| `wireplumber` | HDMI channel detection and audio-device policy |
| `udiskie` | USB automounting, notifications, and tray controls for safe removal |
| `omarchy-apps` | Scoped Flea/Omarchy QML compatibility and desktop-palette bridge |
| `wallpapers/dynamic-system` | Colour-calibrated morning/day/evening/night wallpaper set |

## Screenshots

![Screenshot of my Hyprland setup](images/screenshot.png)

## Install (repo → system)

Copies dotfiles from this repo into `~/.config/`. Existing configs are **backed up** before being replaced.

```bash
git clone https://github.com/MaxGiuP/Hyprland-dotfiles
cd Hyprland-dotfiles
bash install.sh
```

Run with `-n` first to preview what will change without touching anything:

```bash
bash install.sh -n
```

Log out and back into Hyprland after installing.

The installer also deploys the curated dynamic wallpaper set to
`~/Pictures/Wallpapers/dynamic-system`. Existing active period wallpapers are
moved into a timestamped archive before the new set is installed.

### KDE Wallet auto-unlock

KIO accounts such as Google Drive use KDE Wallet for credentials. On Arch,
install the PAM integration so SDDM can unlock the `kdewallet` wallet with the
login password instead of prompting when Dolphin starts:

```bash
sudo pacman -S --needed kwallet-pam
```

The wallet password must match the login password. SDDM's standard PAM config
unlocks the wallet during a password-based login, and Hyprland starts
`/usr/lib/pam_kwallet_init` to connect the desktop session to that wallet.

### USB drives

Hyprland starts `udiskie.service` after importing the graphical session environment.
Removable drives mount automatically and appear in Dolphin. The Quickshell tray
shows a removable-drive icon while devices are connected; its menu can open,
unmount, or safely power off a drive. Wait for a successful removal before
unplugging. The small `UEFI_NTFS` helper partition on Rufus installer sticks is
excluded from automatic mounting; internal system disks use udiskie's defaults.

On Arch, install the runtime dependencies if they are missing:

```bash
sudo pacman -S --needed udisks2 udiskie libappindicator libnotify python-yaml
```

Current Arch kernels provide FAT, exFAT, and NTFS3 mounting support. Filesystem
creation/checking tools are optional: `dosfstools`, `exfatprogs`, and `ntfs-3g`.

### Flea and selected Omarchy applications

[Installation and compatibility notes](tools/omarchy-apps/README.md) cover the
user-local Flea build, shared Omarchy widgets, signed runtime dependencies, and
live Quickshell palette bridge. This does not install the Omarchy desktop or
change the default file manager. Other Omarchy apps need individual checks.

## Update (system → repo)

Captures your current live configs back into the repo so you can commit them:

```bash
bash update.sh
```

This will show a diff of what changed and ask before overwriting each config in the repo. Then it offers to commit and push.

Run with `-n` for a dry-run preview:

```bash
bash update.sh -n
```

## Script flags

| Flag | Effect |
|------|--------|
| `-y` | Skip all confirmation prompts |
| `-n` | Dry-run — show changes, touch nothing |
