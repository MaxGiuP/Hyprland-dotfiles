-- Execute the actual rule declarations with a small recording compositor API.
local rules = {}
package.preload["hyprland.lib"] = function()
    return { window_rule = function(rule) table.insert(rules, rule) end,
             layer_rule = function() end }
end
hl = {workspace_rule = function() end, window_rule = function() end, on = function() end}
dofile(os.getenv("HOME") .. "/.config/hypr/hyprland/rules.lua")
local blanket
for _, rule in ipairs(rules) do
    if rule.match.class == ".*" and rule.opacity then blanket = rule.opacity end
    if rule.opacity == "0.99 0.96" then error("Content windows still have wallpaper bleed-through") end
end
assert(blanket == "1 1", "Default content windows must be opaque")
print("Desktop content-opacity regression passed")
