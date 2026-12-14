# Desktop controls and recovery

The left sidebar opens on the last page used. New profiles start on Today. Use the arrow keys in the navigation rail, Ctrl+Page Up or Ctrl+Page Down to switch pages, and Alt+Left to return from a tool. The rail moves above the content at narrow widths. Today supports quick tasks, notes and three pinned shortcuts. Settings → Sidebar dashboard controls card order and visibility. News and market cards request updates while visible.

The optional Jev task check runs only when you press Check on a draft. That sends the draft to TypeSafe. The helper needs a separate local key and a build with `sh scripts/desktop_expansion/jev/build.sh` from the Quickshell configuration directory. Disable the feature in Sidebar dashboard to hide it.

In the right sidebar, expand a Bluetooth device to connect, disconnect, pair or forget it. One status line shows progress until the adapter responds. A clock indicates a slow operation still in progress. Scan starts discovery on the selected adapter. Closing the dialog stops discovery.

## Games and power

Hyprland uses fullscreen VRR on supported displays. If it flickers, set `vrr = 0` in `hyprland/general.lua`. In Settings → Gaming, Game Mode can temporarily request Performance via `powerprofilesctl`. Closing the last game releases the hold. A manual Power Saver selection takes priority. The two switches control automatic activation and the performance request separately.

## Optional user timers

Install the matching executables from `dotfiles/.local/bin` and units from `dotfiles/.config/systemd/user`. Check the paths in `ii-recovery` before enabling that timer.

- `ii-recovery.timer` keeps the last five completed daily copies of Hyprland Lua settings, the desktop preferences file, selected Mod Organizer profiles and Skyrim and Oblivion saves. It requires copy-on-write clones on one filesystem. Files live in `$XDG_STATE_HOME/ii-recovery` or `~/.local/state/ii-recovery`, with paths relative to home. Close the affected app and copy the needed files from one restore point. Keep independent backups on another drive as well.
- `ii-nvme-health.timer` checks UDisks2 every six hours and sends a desktop notification when a new warning occurs. Run `ii-nvme-health --check` for a count without sending notifications.

```sh
systemctl --user daemon-reload
systemctl --user enable --now ii-nvme-health.timer ii-recovery.timer
```

Disable either timer with `systemctl --user disable --now` followed by its name. Disabling the recovery timer preserves existing restore points.

## Machine-specific examples

The files in `system-overrides` are separate from the desktop. Review the memory budget and current huge-page users before adopting the 32 GiB host examples. The zram generator caps compressed swap at 12 GiB and the sysctl reserves 256 huge pages. The Ollama drop-in sets the default idle timeout to two minutes. Monthly Btrfs scrubbing on this machine uses the distribution's `btrfs-scrub@-.timer` for the root filesystem.

## Checks

Run the sidebar interaction tests with Qt 6 and Python 3. The recovery test needs a checkout on a filesystem that supports reflinks.

```sh
python dotfiles/.config/quickshell/ii/scripts/tests/bluetooth_sidebar.py
python dotfiles/.config/quickshell/ii/scripts/tests/sidebar_left_layout.py
python tests/test_nvme_health.py
python tests/test_recovery.py
```
