-- Reapply Quickshell's persistent effect preference after startup/config reload.
-- The controller validates values and updates live keywords without another reload.
local function apply_desktop_effects()
    local home = os.getenv("HOME")
    if not home then return end
    local script = home .. "/.config/quickshell/ii/scripts/hyprland/desktop_effects.py"
    hl.exec_cmd("python3 " .. string.format("%q", script))
end
hl.on("hyprland.start", apply_desktop_effects)
hl.on("config.reloaded", apply_desktop_effects)
