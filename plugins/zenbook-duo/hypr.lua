-- ASUS ZenBook Duo (UX482) ScreenPad Plus integration.
local function sync_duo()
    hl.exec_cmd(os.getenv("HOME") .. "/.local/bin/ii-zenbook-duo sync")
end

hl.on("hyprland.start", sync_duo)
hl.on("config.reloaded", sync_duo)
