-- nwg-displays monitor overrides can be added here in Lua.
-- Display settings saved by Quickshell are loaded optionally so a fresh
-- install without a pre-existing monitor_layout.lua boots cleanly.
local ok, err = pcall(require, "hyprland.monitor_layout")
if not ok and not tostring(err):find("module 'hyprland.monitor_layout' not found", 1, true) then
    print("[monitors] " .. tostring(err))
end
