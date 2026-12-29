local h = require("hyprland.lib")

-- Quickshell Settings > Hyprland > Startup can switch individual commands off
-- and add extra ones; both lists live in the generated settings_ui_autostart.lua.
local ok_ui, ui = pcall(require, "hyprland.settings_ui_autostart")
if not ok_ui or type(ui) ~= "table" then ui = {} end
local disabled = {}
for _, command in ipairs(ui.disabled or {}) do disabled[command] = true end
local function start(command)
    if not disabled[command] then h.exec_on_start(command) end
end

-- Bar, wallpaper
start("bash ~/.config/hypr/hyprland/scripts/__restore_video_wallpaper.sh")
start("python3 ~/.config/quickshell/$qsConfig/scripts/colors/apply_gnome_accent.py")

-- Core components (authentication, lock screen, notification daemon)
start("gnome-keyring-daemon --start --components=secrets")
start("/usr/lib/pam_kwallet_init")
start("dbus-update-activation-environment --all")
start("sleep 1 && dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE DBUS_SESSION_BUS_ADDRESS HYPRCURSOR_THEME HYPRCURSOR_SIZE")
start("~/.config/hypr/hyprland/scripts/quickshell_restart_from_hyprland.sh $qsConfig")
start("systemctl --user start phonelinkd.service")
start("systemctl --user start lunar.service")
start("systemctl --user start ii-settings.service")
start("sleep 3 && ~/.local/bin/phonelink --background")

-- Removable media: import the session environment before starting the tray.
start("dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY XDG_CURRENT_DESKTOP && systemctl --user start udiskie.service")

-- Audio
start("if command -v easyeffects >/dev/null 2>&1; then exec easyeffects --hide-window --service-mode; fi")

-- Clipboard: a single service owns both MIME watchers and policy-aware ingress.
start("systemctl --user start ii-clipboard-capture.service")

-- Cursor
start("hyprctl setcursor Adwaita 32")
start("~/.config/hypr/hyprland/scripts/load_relative_pointer_speed.sh")

-- Monitor and XWayland follow-up
start("~/.config/hypr/hyprland/scripts/focus_primary_monitor.sh")
start("~/.config/hypr/hyprland/scripts/set_primary_xwayland_monitor.sh")

-- Fix dock pinned apps not launching properly (https://github.com/end-4/dots-hyprland/issues/2200)
-- This causes https://github.com/end-4/dots-hyprland/issues/2427
-- h.exec_on_start("sleep 3.5 && hyprctl reload && sleep 0.5 && touch ~/.config/quickshell/ii/shell.qml")

-- Extra startup commands added in Quickshell Settings.
for _, command in ipairs(ui.extra or {}) do h.exec_on_start(command) end
