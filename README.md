<h1 align="center"><img src="images/hyprland.svg" width="100%" alt="Hyprland dotfiles for Arch Linux and Quickshell"></h1>

<p align="center">
  <a href="#get-started"><strong>Install</strong></a> &middot;
  <a href="images/screenshot.png">Desktop</a> &middot;
  <a href="DESKTOP.md">Shortcuts</a> &middot;
  <a href="docs/SETUP.md">Guide</a>
</p>

A personal **Hyprland** desktop built on [end-4’s Illogical Impulse](https://github.com/end-4/dots-hyprland). Quickshell puts your agenda, tasks and tools on the left, with audio, Bluetooth and notifications on the right. Both sidebars open on the monitor under your pointer.

<p align="center">
  <a href="images/sidebar/today.png"><img src="images/sidebar/today.png" width="32%" alt="Today with market charts, quick tasks, upcoming events and a focus timer"></a>
  <a href="images/sidebar/tasks.png"><img src="images/sidebar/tasks.png" width="32%" alt="Tasks sidebar with a Kanban board, activity and events"></a>
  <a href="images/sidebar/calculator.png"><img src="images/sidebar/calculator.png" width="32%" alt="Scientific calculator in the Tools sidebar"></a>
</p>
<p align="center"><sub>Sample tasks, events and market quotes &nbsp; · &nbsp; <a href="images/sidebar/board.png">Expanded board</a></sub></p>

## Get started

This configuration targets **Arch Linux, Hyprland 0.55+ with Lua, and Quickshell**. Start with a working desktop and install Git, Bash and rsync. Check the [first-launch requirements](docs/SETUP.md#before-installing) for the native notification plugin.

**Preview the changes first.** These commands clone the repository and show what the installer would change.

```bash
git clone https://github.com/MaxGiuP/Hyprland-dotfiles.git
cd Hyprland-dotfiles
bash install.sh -n -y
```

> [!IMPORTANT]
> Back up your configuration and check the [monitor layout](dotfiles/.config/hypr/hyprland/monitor_layout.lua) against your outputs. The installer mirrors most selected folders and can delete local files. Its backups contain only the files it replaces or removes.

Run `bash install.sh` as your desktop user, choose which groups to install, then sign out and back in. The [setup guide](docs/SETUP.md) covers optional services, USB drives, KDE Wallet and restoring individual files.

## First shortcuts

| Keys | Action |
| --- | --- |
| <kbd>Super</kbd> + <kbd>A</kbd> | Toggle the left sidebar on the last page you used |
| <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>A</kbd> | Switch between the compact and expanded sidebar |
| <kbd>Super</kbd> + <kbd>Alt</kbd> + <kbd>A</kbd> | Pin or unpin the left sidebar |
| <kbd>Ctrl</kbd> + <kbd>F</kbd> | Search the current board, activity, events or tools |
| <kbd>Super</kbd> + <kbd>N</kbd> | Open quick settings and notifications |
| <kbd>Super</kbd> + <kbd>I</kbd> | Open desktop settings |
| <kbd>Super</kbd> + <kbd>/</kbd> | Show the shortcut sheet |

## Make it yours

| Area | Where to start |
| --- | --- |
| Windows and displays | [Hyprland entry point](dotfiles/.config/hypr/hyprland.lua) · [Keybindings](dotfiles/.config/hypr/hyprland/keybinds.lua) · [Monitor layout](dotfiles/.config/hypr/hyprland/monitor_layout.lua) |
| Panels and widgets | [Quickshell](dotfiles/.config/quickshell/ii) · [Left sidebar](dotfiles/.config/quickshell/ii/modules/ii/sidebarLeft) · [Right sidebar](dotfiles/.config/quickshell/ii/modules/ii/sidebarRight) |
| Appearance | [Dynamic wallpapers](wallpapers/dynamic-system) · [GTK](dotfiles/.config/gtk-4.0) · [Kvantum](dotfiles/.config/Kvantum) |
| Audio and devices | [PipeWire](dotfiles/.config/pipewire) · [WirePlumber](dotfiles/.config/wireplumber) · [Removable drives](docs/SETUP.md#usb-drives) |
| Maintenance | [Save local changes](docs/SETUP.md#save-local-changes) · [Gaming and recovery timers](DESKTOP.md#games-and-power) · [Checks](DESKTOP.md#checks) |

The shell adapts icons, networking and brightness controls from [Caelestia Shell](https://github.com/caelestia-dots/shell). See the [desktop guide](DESKTOP.md) for day-to-day controls and the [configuration tree](dotfiles/.config) for the full set of applications.
