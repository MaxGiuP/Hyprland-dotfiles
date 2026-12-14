# Desktop controls and recovery

[Project overview](README.md) · [Setup and recovery](docs/SETUP.md) · [Keybindings](dotfiles/.config/hypr/hyprland/keybinds.lua)

## Sidebars and monitors

Use **Super+A** for the left sidebar and **Super+N** or **Super+S** for the right. A shortcut checks the pointer position when you press it. Clicking a bar button opens the panel on that bar’s display. Moving the pointer afterwards leaves the panel in place.

Use **Super+Shift+A** to change the width and **Super+Alt+A** to pin or unpin the left sidebar. A pinned panel reserves space on its display. To move it, click the left sidebar button on the other display.

## Tasks and tools

The left sidebar opens on the last page used. New profiles start on Today. Use the arrow keys in the navigation rail, Ctrl+Page Up or Ctrl+Page Down to switch pages, and Alt+Left to return from a tool. The rail moves above the content at narrow widths.

**Today** shows up to four tasks and three calendar events. It includes work in progress, deadlines within a week either side of today, and undated local tasks added or edited today. Use **All tasks** for the full board. You can also capture a quick task, open a note or pin three shortcuts.

**Events** shows calendar appointments for the next 7, 30 or 90 days. Task deadlines stay on the board. In Board, Activity, Events or Tools, press **Ctrl+F** to filter the current view and **Esc** to close search. A task draft stays in place while you search.

The optional Jev task check runs only when you press Check on a draft. That sends the draft to TypeSafe. The helper needs a separate local key and a build with `sh scripts/desktop_expansion/jev/build.sh` from the Quickshell configuration directory. Disable the feature in Sidebar dashboard to hide it.

### Market watchlist

In **Settings → Sidebar dashboard**, enable **Market watchlist** and move it to the top to put it under the date on Today. New profiles start with the watchlist off. The initial list includes the FTSE 100, S&P 500 and Nasdaq Composite. Use the sliders on the card to enter up to eight Yahoo Finance symbols.

Each row shows a month of prices and the percentage change from the previous close. Quotes can be delayed. Check the time beside each symbol, especially outside trading hours. The card requests updates every 15 minutes while visible. Click refresh to check sooner.

## Bluetooth

Open Bluetooth in the right sidebar. When more than one adapter is available, use the selector above the device list. Switching the view preserves existing connections. If another adapter holds the saved pairing, the device row identifies it and offers to use that adapter. Choose Pair to create a pairing on the selected adapter.

Expand a Bluetooth device to connect, disconnect, pair or forget it. One status line shows progress until the adapter responds. A clock indicates a slow operation still in progress. Scan starts discovery on the selected adapter. Closing the dialog stops discovery.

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

Run the sidebar interaction tests with Quickshell, Qt 6 and Python 3. The recovery test needs a checkout on a filesystem that supports reflinks.

```sh
python dotfiles/.config/quickshell/ii/scripts/tests/bluetooth_sidebar.py
python dotfiles/.config/quickshell/ii/scripts/tests/sidebar_left_layout.py
python dotfiles/.config/quickshell/ii/scripts/tests/sidebar_fields.py
python dotfiles/.config/quickshell/ii/scripts/tests/sidebar_home.py
python dotfiles/.config/quickshell/ii/scripts/tests/market_quotes.py
python dotfiles/.config/quickshell/ii/scripts/tests/sidebar_right_layout.py
python dotfiles/.config/quickshell/ii/scripts/tests/sidebar_screen.py
python tests/test_nvme_health.py
python tests/test_recovery.py
```
