# Desktop controls and recovery

[Project overview](README.md) · [Setup and recovery](docs/SETUP.md) · [Keybindings](dotfiles/.config/hypr/hyprland/keybinds.lua)

## Sidebars and monitors

Use **Super+A** for the left sidebar and **Super+N** or **Super+S** for the right. A shortcut checks the pointer position when you press it. Clicking a bar button opens the panel on that bar’s display. Moving the pointer afterwards leaves the panel in place.

Use **Super+Shift+A** to change the width and **Super+Alt+A** to pin or unpin the left sidebar. A pinned panel reserves space on its display. To move it, click the left sidebar button on the other display.

## Keyboard and window movement

Press **Super+F1** to search the current shortcuts. **Ctrl+F** focuses the search field. **Esc** clears a search, then closes the guide. **Super+/** is also available on layouts with a direct slash key.

| Keys | Action |
|---|---|
| Super + Arrow | Focus a nearby window in that direction, then the adjacent display at the edge. |
| Super + Shift + Arrow | Swap tiles or nudge a floating window by 64 logical pixels. Press again at a shared screen edge to transfer. |
| Super + Ctrl + Arrow | Adjust the active window size in 24-pixel steps. Hold to repeat. |
| Super + Alt + Arrow | Go to a neighboring workspace or workspace row. |
| Super + Backspace | Switch the layout of matching keyboards together. You can also click the layout indicator. |
| Super + Period | Open the emoji picker. |
| Super + Shift + T | Select an area and copy recognized text. Cancelling preserves the clipboard. |
| Super + Shift + L | Request a lock and only suspend after lock confirmation. |

Moves and resizes skip pinned or fullscreen application windows. The directional controls use screen edges and scaling to avoid unintentional transfers between displays with different vertical offsets.

## Pinned overlay widgets

Open the overlay with **Super+G**. Position a widget with its title bar and resize it from the edges. Pin it to keep it visible after closing the overlay. The lock icon switches between a fixed position and dragging. When movement is enabled, use the title bar while the editor is open or drag the body after closing it. The mouse button controls whether the widget receives clicks. To pass all input through, turn off both movement and clicks.

## Notifications and authentication

Open the notification centre with **Super+N**. Up to three banners appear on one display. Hover to pause a banner or use **×** to hide it and keep the message in the centre. Apps that supply progress show a percentage. While you use a fullscreen app, regular notifications go to the centre silently. Pinned widgets pass mouse and keyboard input through to the fullscreen app until you open the editor with **Super+G**.

**Copy code** copies a recognised one-time code from a desktop or phone notification. Expand the message to read it. Recognised codes stay out of saved notification history and leave the centre after ten minutes at most. Hidden phone messages stay hidden. The button uses `wl-copy --sensitive` with a 60-second timeout. A later copy replaces the code normally. Clipboard managers decide whether to honour the sensitive flag.

When a system authentication request is pending, select **Authentication** or press **Super+Ctrl+P** to open the Polkit dialog. Check the action, type the password and press **Enter**. **Esc** cancels. When every display is fullscreen, a short passive hint shows the shortcut. The dialog only takes keyboard focus after you open it.

## Typing assistance

Open **Settings → Peripherals → Keyboard**. **Word suggestions** enables the assistant. Turn off **Correct clear typos on Space** to keep suggestions without automatic edits. English, German and Italian work together independently of the key layout.

Try typing `teh` and a space. Press **Backspace** immediately to restore the original, or choose **Undo**. Pressing Space again keeps your spelling. Up to three alternatives appear near the bottom of the focused display or above the keys when **Super+K** opens the on-screen keyboard.

- The desktop registers a native Wayland input method for both physical and on-screen typing. No browser extension, special launch flags or per-page activation are needed. Try it in a Brave or Firefox message box, a GNOME Text Editor document, or the sidebar chat, translation input and task notes. Mousepad and gedit use the GTK accessibility bridge in untitled and plain text documents.
- The assistant skips fields marked as private, password, PIN, URL, number or terminal. It also skips fullscreen windows, XWayland, known games, terminals, code editors and source files. LibreOffice uses its own correction. Apps must supply current text and cursor information. Web editors can look identical to ordinary text fields, so code detection also uses window and text clues. In ambiguous browser fields, suggestions may start on the second word.
- Processing stays on the desktop. Only a short portion of the text around the caret is used. The assistant never grabs the keyboard, writes a typing history or uses the clipboard. The word lists work offline.
- On Arch, the native helper uses Python, PyGObject and `python-pywayland`. GTK integration uses AT-SPI. The compositor must offer input-method-v2 and have a free input method slot. Run `qs ipc -c ii call typing status` to check for `wayland`. Turning off **Word suggestions** releases the slot. A built-in vocabulary works offline. To install larger frequency lists, run `python3 ~/.config/quickshell/ii/scripts/typing/install_lists.py` with Python msgpack or pip available. This optional command downloads three checksum-verified [wordfreq data files](https://github.com/rspeer/wordfreq#license). The filtered rankings in `~/.local/share/ii-typing/` retain [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). They include freely available SUBTLEX data from Marc Brysbaert and colleagues.

## Tasks and tools

The left sidebar opens on the last page used. New profiles start on Today. Use the arrow keys in the navigation rail, Ctrl+Page Up or Ctrl+Page Down to switch pages, and Alt+Left to return from a tool. The rail moves above the content at narrow widths.

**Today** shows up to four tasks and three calendar events. It includes work in progress, deadlines within a week either side of today, and undated local tasks added or edited today. Use **All tasks** for the full board. You can also capture a quick task, open a note or pin three shortcuts.

**Events** shows calendar appointments for the next 7, 30 or 90 days. Task deadlines stay on the board. In Board, Activity, Events or Tools, press **Ctrl+F** to filter the current view and **Esc** to close search. A task draft stays in place while you search.

The optional Jev task check runs only when you press Check on a draft. That sends the draft to TypeSafe. The helper needs a separate local key and a build with `sh scripts/desktop_expansion/jev/build.sh` from the Quickshell configuration directory. Disable the feature in Sidebar dashboard to hide it.

### Market watchlist

In **Settings → Sidebar dashboard**, enable **Market watchlist** and move it to the top to put it under the date on Today. New profiles start with the watchlist off. The initial list includes the FTSE 100, S&P 500 and Nasdaq Composite. Use the sliders on the card to enter up to eight Yahoo Finance symbols.

Each row shows a month of prices and the percentage change from the previous close. Quotes can be delayed. Check the time beside each symbol, especially outside trading hours. The card requests updates every 15 minutes while visible. Click refresh to check sooner.

## Launcher and dashboard

Search for applications, running windows, settings, calculations and filenames from the overview. Try `window:terminal`, `setting:display`, `file:invoice` or `=2 cm to mm`. Filename lookup checks Desktop, Documents and Downloads with a time and result limit. It skips hidden paths and symlinks. The system dashboard refreshes its health report while visible and distinguishes an incomplete report from a healthy result.

## Sound and displays

Choose **Remember output and volume** on a playing app to restore its route when the device is available. Remove unwanted entries under **Remembered applications**. In Display settings, preview a change and select **Keep changes** before the countdown ends. **Save automatic profile** records the current layout, scale, rotation and refresh rates for that combination of displays. Include the current audio output only if reconnecting those displays should switch sound too.

## Bluetooth

Open Bluetooth in the right sidebar. When more than one adapter is available, use the selector above the device list. Switching the view preserves existing connections. If another adapter holds the saved pairing, the device row identifies it and offers to use that adapter. Choose Pair to create a pairing on the selected adapter.

Expand a Bluetooth device to connect, disconnect, pair or forget it. One status line shows progress until the adapter responds. A clock indicates a slow operation still in progress. Scan starts discovery on the selected adapter. Closing the dialog stops discovery.

Enable **Reconnect on drop** for a paired device to retry a lost connection at most three times. Choosing Disconnect cancels pending attempts.

## Games and power

Hyprland uses fullscreen VRR on supported displays. If it flickers, set `vrr = 0` in `hyprland/general.lua`. In Settings → Gaming, Game Mode can temporarily request Performance via `powerprofilesctl`. Closing the last game releases the hold. A manual Power Saver selection takes priority. Automatic activation, the performance request and background scheduling have separate switches. Game Mode can defer update, news and wallpaper checks. The **Brave Performance** launcher shows busy processes by role. Use **Brave · Low priority** after closing the browser normally to start a separate low-priority session.

In Peripherals, check that sensitivity is shared with relative input in games. The helper builds the plugin against the installed Hyprland headers using a C++26 compiler, pkg-config and jq. It leaves hardware DPI alone. Rebuilds use a new cache entry when the plugin source or Hyprland ABI changes.

## Quickshell recovery

The shell guard checks QML in a separate process. If a reload fails and the error persists, it archives the failing source files before restoring a previously validated configuration. Recovery covers QML, JavaScript and module descriptors. Find the archived copies in `~/.local/state/ii-shell-guard/failed-*` or the corresponding XDG state directory. While editing, create a file named `disabled` in the guard directory to suspend automatic restoration. Run `ii-shell-guard check` to validate the current files.

## Optional user timers

Select the desktop helpers and systemd units in the installer, or install the matching executables from `dotfiles/.local/bin` and units from `dotfiles/.config/systemd/user`. Check the paths in `ii-recovery` before enabling that timer.

- `ii-recovery.timer` keeps the last five completed daily copies of Hyprland settings, Quickshell sources, desktop preferences, helper scripts, selected Mod Organizer profiles and Skyrim and Oblivion saves. It requires copy-on-write clones on one filesystem. Files live in `$XDG_STATE_HOME/ii-recovery` or `~/.local/state/ii-recovery`, with paths relative to home. Close the affected app and copy the needed files from one restore point. Keep independent backups on another drive as well.
- `ii-storage-check.timer` warns when available space on the system or boot volume runs low or Btrfs metadata approaches capacity. It repeats a warning only if the level increases.
- `ii-nvme-health.timer` checks UDisks2 every six hours and sends a desktop notification when a new warning occurs. Run `ii-nvme-health --check` for a count without sending notifications.

```sh
systemctl --user daemon-reload
systemctl --user enable --now ii-nvme-health.timer ii-recovery.timer ii-storage-check.timer
```

Disable any timer with `systemctl --user disable --now` followed by its name. Disabling the recovery timer preserves existing restore points.

### Encrypted copies on a second disk

The optional `ii-volume-backup.timer` requires Restic, a working local recovery service, and a disk mounted at `/mnt/iibackup` or `/run/media/$USER/Volume`. Configure a private `~/.local/share/ii-backup` directory with the filesystem UUID in `volume-uuid` and a strong Restic password in `recovery.key`. Limit the files to owner access and keep a second copy of the key off the computer. The tools verify the mounted device before writing. For unattended runs, provide a mount that works without a login prompt.

Only use `ii-volume-backup init` for a new repository. Run `ii-volume-backup`, then `ii-volume-backup verify` and `ii-volume-backup list` before enabling the timer. To test a restore, create an empty private directory and pass its absolute path to `ii-volume-backup restore`. The timer makes a daily encrypted copy. It never prunes the external repository.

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
python dotfiles/.config/quickshell/ii/scripts/tests/desktop_search_health.py
python dotfiles/.config/quickshell/ii/scripts/tests/test_game_background.py
python -m unittest discover -s dotfiles/.config/quickshell/ii/scripts/tests -p test_av_preferences.py
python dotfiles/.config/quickshell/ii/scripts/tests/overlay_pinning.py
python dotfiles/.config/quickshell/ii/scripts/tests/test_keyboard_layout.py
python dotfiles/.config/quickshell/ii/scripts/tests/test_cheatsheet.py
python dotfiles/.config/quickshell/ii/scripts/tests/test_shortcut_actions.py
lua dotfiles/.config/hypr/hyprland/tests/window_arrows.lua dotfiles/.config/hypr/hyprland/lib.lua
python tests/test_brave.py
python tests/test_nvme_health.py
python tests/test_recovery.py
```
