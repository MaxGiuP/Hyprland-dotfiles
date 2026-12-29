local h = require("hyprland.lib")

-- Wayland
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")

-- Applications
hl.env("XDG_DATA_DIRS", "/usr/local/share:/usr/share:/var/lib/flatpak/exports/share:" .. h.expand("$HOME/.local/share/flatpak/exports/share"))
hl.env("XDG_MENU_PREFIX", "arch-")

-- Themes
hl.env("QT_QPA_PLATFORM", "wayland")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")

-- Virtual environment
hl.env("ILLOGICAL_IMPULSE_VIRTUAL_ENV", h.expand("~/.local/state/quickshell/.venv"))

-- Terminal application
hl.env("TERMINAL", "kitty -1")
-- hl.env("GTK_USE_PORTAL", "1")

-- Cursor
hl.env("XCURSOR_THEME", "Adwaita")
-- HYPRCURSOR_THEME is intentionally unset so Hyprland falls back to the Adwaita XCursor theme.
hl.env("XCURSOR_SIZE", "32")
hl.env("HYPRCURSOR_SIZE", "32")

-- GTK_THEME and GTK_ICON_THEME are managed through gsettings/settings.ini.
-- Setting them here hard-codes a theme name and overrides theme sync behavior.
-- hl.env("GDK_BACKEND", "wayland,x11")

-- Language: respect the system locale from /etc/locale.conf / login environment
-- instead of forcing a locale that may not be generated on fresh installs.
local sys_lang = os.getenv("LANG")
if sys_lang and sys_lang ~= "" then
    hl.env("LANG", sys_lang)
end
