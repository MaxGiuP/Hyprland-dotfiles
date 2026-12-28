-- ASUS ZenBook Duo ScreenPad Plus hotkeys (global submap).
local h = require("hyprland.lib")
h.bind([[]], [[XF86Launch6]], [[exec]], [[~/.local/bin/ii-zenbook-duo toggle-screenpad]], { description = [[Toggle ScreenPad Plus]] })
h.bind([[Super+Alt]], [[P]], [[exec]], [[~/.local/bin/ii-zenbook-duo toggle-screenpad]], { description = [[Toggle ScreenPad Plus]] })
