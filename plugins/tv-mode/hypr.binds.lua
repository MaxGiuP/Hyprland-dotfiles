-- TV mode keybind (loaded inside the global submap when 'tv-mode' is enabled).
local h = require("hyprland.lib")
h.bind([[Super+Shift]], [[G]], [[exec]], [[~/.config/hypr/hyprland/scripts/tv_mode/start.sh]], { description = [[Start TV mode]] })
