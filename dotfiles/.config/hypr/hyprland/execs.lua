local h = require("hyprland.lib")

-- Bar, wallpaper
h.exec_on_start("bash ~/.config/hypr/hyprland/scripts/__restore_video_wallpaper.sh")
h.exec_on_start("python3 ~/.config/quickshell/$qsConfig/scripts/colors/apply_gnome_accent.py")

-- Core components (authentication, lock screen, notification daemon)
h.exec_on_start("gnome-keyring-daemon --start --components=secrets")
h.exec_on_start("/usr/lib/pam_kwallet_init")
h.exec_on_start("dbus-update-activation-environment --all")
h.exec_on_start("sleep 1 && dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE DBUS_SESSION_BUS_ADDRESS HYPRCURSOR_THEME HYPRCURSOR_SIZE")
h.exec_on_start("~/.config/hypr/hyprland/scripts/quickshell_restart_from_hyprland.sh $qsConfig")
h.exec_on_start("systemctl --user start kdeconnect-bridge.service tv-mode-daemon.service kdeconnect-cursor-sync.service")

-- Removable media: import the session environment before starting the tray.
h.exec_on_start("dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY XDG_CURRENT_DESKTOP && systemctl --user start udiskie.service")

-- Audio
h.exec_on_start("if command -v easyeffects >/dev/null 2>&1; then exec easyeffects --hide-window --service-mode; fi")
h.exec_on_start("systemctl --user start input-remapper.service")

-- Clipboard: history
-- h.exec_on_start("wl-paste --watch cliphist store &")
h.exec_on_start("wl-paste --type text --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'")
h.exec_on_start("wl-paste --type image --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'")

-- Cursor
h.exec_on_start("hyprctl setcursor Adwaita 32")
h.exec_on_start("~/.config/hypr/hyprland/scripts/load_relative_pointer_speed.sh")

-- Monitor and XWayland follow-up
h.exec_on_start("~/.config/hypr/hyprland/scripts/focus_primary_monitor.sh")
h.exec_on_start("~/.config/hypr/hyprland/scripts/set_primary_xwayland_monitor.sh")

-- Fix dock pinned apps not launching properly (https://github.com/end-4/dots-hyprland/issues/2200)
-- This causes https://github.com/end-4/dots-hyprland/issues/2427
-- h.exec_on_start("sleep 3.5 && hyprctl reload && sleep 0.5 && touch ~/.config/quickshell/ii/shell.qml")
