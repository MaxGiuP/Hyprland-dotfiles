-- Desktop peripheral overrides (input-remapper autoload).
local h = require("hyprland.lib")
h.exec_on_start("systemctl --user start input-remapper.service")
