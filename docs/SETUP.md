# Setup and recovery

[Project overview](../README.md) · [Desktop controls](../DESKTOP.md) · [Installer](../install.sh) · [Capture script](../update.sh)

## Before installing

These are personal configuration files for an existing Arch Linux desktop. The scripts assume you have installed the applications you choose. Run them as your normal user.

- **Desktop** — Hyprland 0.55+ with the [Lua configuration](../dotfiles/.config/hypr/hyprland.lua), Quickshell, a systemd user session, PipeWire and WirePlumber.
- **Tools** — Git, Bash, rsync and Python 3. The installer copies files into your home directory. Install missing packages separately.
- **First launch** — The [startup script](../dotfiles/.config/hypr/hyprland/scripts/start_quickshell.sh) builds a [native notification plugin](../dotfiles/.config/quickshell/ii/native/notification-activation). Have a C compiler, a C++20 compiler, CMake 3.21+, Ninja, pkg-config, Qt 6 development files including private GUI headers, DBus, QML and Quick, Wayland client headers, `wayland-scanner` and `wayland-protocols` available. A failed first build prevents the shell from starting.

Run `hyprctl monitors` in your current session. Compare the output names, positions, refresh rates and scales with the [saved two-monitor layout](../dotfiles/.config/hypr/hyprland/monitor_layout.lua). Keep your existing display configuration if the example does not fit. Also review the [startup applications](../dotfiles/.config/hypr/hyprland/execs.lua) and [audio policy](../dotfiles/.config/wireplumber) for hardware-specific settings.

## Preview and install

Start in the repository root. Keep an independent backup of `~/.config` and any wallpapers you want to preserve.

| Command | Effect |
| --- | --- |
| `bash install.sh -n -y` | Preview all groups without prompts or deployment |
| `bash install.sh` | Confirm each group before copying it into your home directory |
| `bash install.sh --with-settingsd` | Also offer to build, install and start the optional [settings service](../tools/ii-settingsd/README.md) using Cargo and systemd |

The preview lists up to 20 changes per existing configuration folder. Most selected groups use rsync with `--delete`, so a local file missing from the repository can be removed. The shared `systemd` and `user-tmpfiles.d` folders receive an overlay that preserves unrelated entries.

For the full shell, include `hypr`, `quickshell`, `illogical-impulse` and the matching user units. The [dynamic wallpaper set](../wallpapers/dynamic-system/README.md) is a separate prompt. It includes morning, day, evening and night versions of the same landscape.

Sign out and back in to Hyprland. Check that the shell responds and inspect the user service if the bar is missing.

```bash
qs -c ii ipc call health ping
systemctl --user status quickshell.service
journalctl --user -u quickshell.service -b -n 60
```

A healthy shell answers `ok`. If startup fails, check the log for missing dependencies or a notification plugin build error.

## Restore files

Replaced and deleted files are saved beside each managed folder under `~/.config/<name>.bak.<timestamp>`. These are partial backups. Copy the files you need back to their original paths. Review newly installed files separately, since they had no earlier copy. Use your independent backup for a complete rollback.

Previous active wallpapers are moved into `~/Pictures/Wallpapers/dynamic-system/archive-<timestamp>/`. Restore the desired files to their corresponding time-of-day folders.

## Save local changes

[update.sh](../update.sh) copies your running configuration **back into the checkout**. Use a normal clone with a `.git` directory, save any uncommitted work first, and start with `bash update.sh -n`.

Run `bash update.sh` to select groups interactively. Decline the commit prompt if you want to examine the full diff first. Check for local paths, account details and secrets before publishing. The commit step stages **all** changes with `git add -A`. Using `-y` without a dry run also approves the commit and push.

## Optional integrations

### KDE Wallet

For KIO accounts such as Google Drive, install the PAM integration if you use SDDM with a password login.

```bash
sudo pacman -S --needed kwallet-pam
```

Use the login password for the `kdewallet` wallet. SDDM handles the PAM login and Hyprland starts `/usr/lib/pam_kwallet_init` to connect the session.

### USB drives

The session starts `udiskie.service` after importing the graphical environment. Install missing dependencies on Arch with the following command.

```bash
sudo pacman -S --needed udisks2 udiskie libappindicator libnotify python-yaml
```

Open a mounted drive in Dolphin from the tray, or use the menu to unmount or power it off. Wait for successful removal before unplugging it. The configuration skips the small `UEFI_NTFS` helper partition on Rufus installer drives. Optional filesystem tools include `dosfstools`, `exfatprogs` and `ntfs-3g`.

### Flea and Omarchy applications

The [compatibility guide](../tools/omarchy-apps/README.md) covers the local Flea build, shared Omarchy widgets, runtime dependencies and Quickshell palette integration. Your existing desktop and default file manager stay in place. Other Omarchy applications need individual checks.
