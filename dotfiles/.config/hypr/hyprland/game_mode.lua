-- The compositor keeps the desktop snapshot when Quickshell restarts.
local M = {}
local desktop_options
local game_options = {
    ["animations.enabled"] = false,
    ["decoration.shadow.enabled"] = false,
    ["decoration.blur.enabled"] = false,
    ["general.gaps_in"] = 0,
    ["general.gaps_out"] = 0,
    ["general.border_size"] = 1,
    ["decoration.rounding"] = 0,
    ["general.allow_tearing"] = true,
}

function M.set_active(active)
    if active == (desktop_options ~= nil) then return end
    if active then
        local snapshot = {}
        for key in pairs(game_options) do
            local value, err = hl.get_config(key)
            assert(value ~= nil, err or ("Unknown compositor option " .. key))
            snapshot[key] = value
        end
        desktop_options = snapshot
        hl.config(game_options)
    else
        hl.config(desktop_options)
        desktop_options = nil
    end
end

function M.set_desktop_motion(enabled)
    if desktop_options then
        desktop_options["animations.enabled"] = enabled
    else
        hl.config({animations = {enabled = enabled}})
    end
end

return M
