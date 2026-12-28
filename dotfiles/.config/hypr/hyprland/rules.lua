local h = require("hyprland.lib")
local window_rule = h.window_rule
local layer_rule = h.layer_rule

-- # ######## Window rules ########

-- A new window should wait for the user if the focused window is truly fullscreen.
local function fullscreenHasFocus()
    local active = hl.get_active_window()
    return active ~= nil and (active.fullscreen & 2) ~= 0
end

local backgroundOnOpen = hl.window_rule({
    match = { class = ".*" },
    enabled = false,
    no_initial_focus = true,
    suppress_event = "fullscreenoutput",
})

local function updateInitialFocusRule()
    local protect = fullscreenHasFocus()
    if backgroundOnOpen:is_enabled() ~= protect then
        backgroundOnOpen:set_enabled(protect)
    end
end

hl.on("window.active", updateInitialFocusRule)
hl.on("window.fullscreen", updateInitialFocusRule)
hl.on("config.reloaded", updateInitialFocusRule)

-- Hyprland also handles tiled fullscreen replacement and automatic group insertion
-- during map. Override those policies only between the two synchronous map events.
local previousMapPolicy
hl.on("window.open_early", function()
    if fullscreenHasFocus() then
        previousMapPolicy = {
            misc = { on_focus_under_fullscreen = hl.get_config("misc.on_focus_under_fullscreen") },
            group = { auto_group = hl.get_config("group.auto_group") },
        }
        hl.config({ misc = { on_focus_under_fullscreen = 0 }, group = { auto_group = false } })
    end
end)
hl.on("window.open", function(window)
    if previousMapPolicy then
        hl.config(previousMapPolicy)
        previousMapPolicy = nil
        local active = hl.get_active_window()
        if window.floating and not window.pinned and active and active.workspace == window.workspace and active ~= window then
            -- A newly raised dialog under the pointer would otherwise take focus on motion.
            hl.dispatch(hl.dsp.window.alter_zorder({ window = "address:" .. window.address, mode = "bottom" }))
        end
    end
end)

-- Keep misc.focus_on_activate = false so background apps cannot steal keyboard
-- focus on their own, while still letting an intentional notification click in
-- Quickshell transfer focus to the activated window (including across workspaces,
-- monitors, window groups, and special workspaces).
local notificationActivationUntil = 0
local notificationActivationToken = ""
local notificationActivatedToken = ""

local function resolveWindowByAddress(target)
    -- Event callbacks (e.g. window.urgent) hand us an HL.Window *userdata*, not a
    -- table. tostring() on it yields "HL.Window(0x...)", which never matches an
    -- address, so read .address from any non-string object first.
    local kind = type(target)
    if kind == "table" or kind == "userdata" then
        local ok, objAddr = pcall(function() return target.address end)
        if not ok or objAddr == nil or tostring(objAddr) == "" then
            return nil
        end
        target = tostring(objAddr)
    end
    local addr = tostring(target or ""):lower()
    if addr == "" then
        return nil
    end
    for _, candidate in ipairs(hl.get_windows() or {}) do
        if tostring(candidate.address or ""):lower() == addr then
            return candidate
        end
    end
    return nil
end

local function moveCursorIntoWindowIfOutside(window)
    if not window then
        return
    end
    local at = window.at
    local size = window.size
    if type(at) ~= "table" or type(size) ~= "table" then
        return
    end
    local wx = tonumber(at.x or at[1])
    local wy = tonumber(at.y or at[2])
    local ww = tonumber(size.x or size[1])
    local wh = tonumber(size.y or size[2])
    if not (wx and wy and ww and wh and ww > 0 and wh > 0) then
        return
    end
    local cursor = hl.get_cursor_pos()
    local cx = type(cursor) == "table" and tonumber(cursor.x or cursor[1]) or nil
    local cy = type(cursor) == "table" and tonumber(cursor.y or cursor[2]) or nil
    if cx and cy and cx >= wx and cx < (wx + ww) and cy >= wy and cy < (wy + wh) then
        return
    end
    hl.dispatch(hl.dsp.cursor.move({
        x = math.floor(wx + ww / 2),
        y = math.floor(wy + wh / 2),
    }))
end

function _G.notification_focus_window(target)
    local window = resolveWindowByAddress(target)
    if not window and type(target) ~= "string" then
        return false
    end
    local addr = window and tostring(window.address) or tostring(target or "")
    if addr == "" then
        return false
    end

    if window and window.workspace and window.workspace.special then
        local mon = window.monitor
        if mon and mon.name and mon.name ~= "" then
            hl.dispatch(hl.dsp.focus({ monitor = tostring(mon.name) }))
        end
        local activeSpecial = mon and mon.active_special_workspace
        local wsName = tostring(window.workspace.name or "")
        local specialKey = wsName:gsub("^special:", "")
        if (not activeSpecial) or tostring(activeSpecial.name or "") ~= wsName then
            if specialKey ~= "" then
                hl.dispatch(hl.dsp.workspace.toggle_special(specialKey))
            else
                hl.dispatch(hl.dsp.workspace.toggle_special())
            end
        end
    end

    hl.dispatch(hl.dsp.focus({ window = "address:" .. addr }))
    if window and window.floating then
        hl.dispatch(hl.dsp.window.bring_to_top())
    end
    moveCursorIntoWindowIfOutside(resolveWindowByAddress(addr) or window)
    return true
end

function _G.notification_activation_grant(seconds, token)
    local duration = tonumber(seconds) or 3
    if duration <= 0 then
        duration = 3
    end
    notificationActivationToken = tostring(token or "")
    -- Quickshell's grant counter restarts at 1 on every shell restart while this
    -- Lua state persists. Clear the previous activation so a stale token from an
    -- older shell generation can never suppress the focus fallback for a new click.
    notificationActivatedToken = ""
    notificationActivationUntil = os.time() + math.ceil(duration)
end

function _G.notification_focus_fallback(token, address)
    local tok = tostring(token or "")
    if tok ~= "" and notificationActivatedToken == tok then
        return false
    end
    return _G.notification_focus_window(address)
end

hl.on("window.urgent", function(window)
    if os.time() > notificationActivationUntil then
        return
    end
    if not window or not window.address or fullscreenHasFocus() then
        return
    end
    if notificationActivationToken ~= "" then
        notificationActivatedToken = notificationActivationToken
    end
    notificationActivationUntil = 0
    _G.notification_focus_window(window)
end)

-- # Disable blur for xwayland context menus
window_rule({
    match = {
        class = [[^()$]],
        title = [[^()$]],
    },
    no_blur = true,
})

-- # Opaque content windows; glass is reserved for terminals and shell surfaces.
window_rule({
    match = {
        class = [[.*]],
    },
    no_blur = false,
})
window_rule({
    match = {
        class = [[.*]],
    },
    opacity = [[1 1]],
})

-- # Extra glass for apps that benefit from more wallpaper bleed-through.
window_rule({
    match = {
        class = [[^(kitty)$]],
    },
    opacity = [[0.92 0.86]],
})
window_rule({
    match = {
        class = [[^(foot|Alacritty|alacritty|org\.wezfurlong\.wezterm|com\.mitchellh\.ghostty)$]],
    },
    opacity = [[0.95 0.95]],
})
window_rule({
    match = {
        class = [[^(codium|Codium|VSCodium|Code|code|code-url-handler|codium-url-handler)$]],
    },
    opacity = [[1 1]],
})
window_rule({
    match = {
        class = [[^(Mailspring|mailspring)$]],
    },
    opacity = [[1 1]],
})
window_rule({
    match = {
        class = [[^(org\.kde\.dolphin|dolphin|Dolphin)$]],
    },
    opacity = [[1 1]],
})

-- # Floating
window_rule({
    match = {
        title = [[^(Open File)(.*)$]],
    },
    center = true,
})
window_rule({
    match = {
        title = [[^(Open File)(.*)$]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[^(Select a File)(.*)$]],
    },
    center = true,
})
window_rule({
    match = {
        title = [[^(Select a File)(.*)$]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[^(Choose wallpaper)(.*)$]],
    },
    center = true,
})
window_rule({
    match = {
        title = [[^(Choose wallpaper)(.*)$]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[^(Choose wallpaper)(.*)$]],
    },
    size = [[(monitor_w*.60) (monitor_h*.65)]],
})
window_rule({
    match = {
        title = [[^(Open Folder)(.*)$]],
    },
    center = true,
})
window_rule({
    match = {
        title = [[^(Open Folder)(.*)$]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[^(Save As)(.*)$]],
    },
    center = true,
})
window_rule({
    match = {
        title = [[^(Save As)(.*)$]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[^(Library)(.*)$]],
    },
    center = true,
})
window_rule({
    match = {
        title = [[^(Library)(.*)$]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[^(File Upload)(.*)$]],
    },
    center = true,
})
window_rule({
    match = {
        title = [[^(File Upload)(.*)$]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[^(.*)(wants to save)$]],
    },
    center = true,
})
window_rule({
    match = {
        title = [[^(.*)(wants to save)$]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[^(.*)(wants to open)$]],
    },
    center = true,
})
window_rule({
    match = {
        title = [[^(.*)(wants to open)$]],
    },
    float = true,
})
window_rule({
    match = {
        class = [[^(blueberry\.py)$]],
    },
    float = true,
})
window_rule({
    match = {
        class = [[^(guifetch)$]],
    },
    float = true,
}) -- FlafyDev/guifetch
window_rule({
    match = {
        class = [[^(pavucontrol)$]],
    },
    float = true,
})
window_rule({
    match = {
        class = [[^(pavucontrol)$]],
    },
    size = [[(monitor_w*.45) (monitor_h*.45)]],
})
window_rule({
    match = {
        class = [[^(pavucontrol)$]],
    },
    center = true,
})
window_rule({
    match = {
        class = [[^(org.pulseaudio.pavucontrol)$]],
    },
    float = true,
})
window_rule({
    match = {
        class = [[^(org.pulseaudio.pavucontrol)$]],
    },
    size = [[(monitor_w*.45) (monitor_h*.45)]],
})
window_rule({
    match = {
        class = [[^(org.pulseaudio.pavucontrol)$]],
    },
    center = true,
})
window_rule({
    match = {
        class = [[^(nm-connection-editor)$]],
    },
    float = true,
})
window_rule({
    match = {
        class = [[^(nm-connection-editor)$]],
    },
    size = [[(monitor_w*.45) (monitor_h*.45)]],
})
window_rule({
    match = {
        class = [[^(nm-connection-editor)$]],
    },
    center = true,
})
window_rule({
    match = {
        class = [[.*plasmawindowed.*]],
    },
    float = true,
})
window_rule({
    match = {
        class = [[kcm_.*]],
    },
    float = true,
})
window_rule({
    match = {
        class = [[.*bluedevilwizard]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[.*Welcome]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[^(.*illogical-impulse.*)$]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[.*Shell conflicts.*]],
    },
    float = true,
})
window_rule({
    match = {
        class = [[org.freedesktop.impl.portal.desktop.kde]],
    },
    float = true,
})
window_rule({
    match = {
        class = [[org.freedesktop.impl.portal.desktop.kde]],
    },
    size = [[(monitor_w*.60) (monitor_h*.65)]],
})
window_rule({
    match = {
        class = [[^(Zotero)$]],
    },
    float = true,
})
window_rule({
    match = {
        class = [[^(Zotero)$]],
    },
    size = [[(monitor_w*.45) (monitor_h*.45)]],
})
window_rule({
    match = {
        class = [[^(kitty)$]],
    },
    center = true,
})
window_rule({
    match = {
        class = [[^(codium)$]],
    },
    no_blur = false,
})

-- # Move
-- # kde-material-you-colors spawns a window when changing dark/light theme. This is to make sure it doesn't interfere at all.
window_rule({
    match = {
        class = [[^(plasma-changeicons)$]],
    },
    float = true,
})
window_rule({
    match = {
        class = [[^(plasma-changeicons)$]],
    },
    no_initial_focus = true,
})
window_rule({
    match = {
        class = [[^(plasma-changeicons)$]],
    },
    move = [[999999 999999]],
})
-- # stupid dolphin copy
window_rule({
    match = {
        title = [[^(Copying — Dolphin)$]],
    },
    move = [[40 80]],
})

-- # Tiling
window_rule({
    match = {
        class = [[^dev\.warp\.Warp$]],
    },
    tile = true,
})

-- # Picture-in-Picture
window_rule({
    match = {
        title = [[^([Pp]icture[-\s]?[Ii]n[-\s]?[Pp]icture)(.*)$]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[^([Pp]icture[-\s]?[Ii]n[-\s]?[Pp]icture)(.*)$]],
    },
    keep_aspect_ratio = true,
})
window_rule({
    match = {
        title = [[^([Pp]icture[-\s]?[Ii]n[-\s]?[Pp]icture)(.*)$]],
    },
    move = [[(monitor_w*.73) (monitor_h*.72)]],
})
window_rule({
    match = {
        title = [[^([Pp]icture[-\s]?[Ii]n[-\s]?[Pp]icture)(.*)$]],
    },
    size = [[(monitor_w*.25) (monitor_h*.25)]],
})
window_rule({
    match = {
        title = [[^([Pp]icture[-\s]?[Ii]n[-\s]?[Pp]icture)(.*)$]],
    },
    float = true,
})
window_rule({
    match = {
        title = [[^([Pp]icture[-\s]?[Ii]n[-\s]?[Pp]icture)(.*)$]],
    },
    pin = true,
})

-- # --- Tearing ---
window_rule({
    match = {
        title = [[.*\.exe]],
    },
    immediate = true,
})
window_rule({
    match = {
        title = [[.*minecraft.*]],
    },
    immediate = true,
})
window_rule({
    match = {
        class = [[^(steam_app).*]],
    },
    immediate = true,
})

-- # Steam: center floating bootstrap/login/update dialogs on the TV instead of
-- # leaving them in a corner while the full UI loads.
window_rule({
    match = {
        class = [[^(steam|Steam|steamwebhelper)$]],
        float = true,
    },
    center = true,
})

-- # TV mode routing is handled by tv-stack-listener only while TV mode is active.
-- # Keep Steam global rules out of Hyprland config so normal Steam launches remain
-- # ordinary desktop windows on the current workspace/monitor.

-- # Keep the focused fullscreen DOOM Eternal window confined when its own pointer lock is inactive.
window_rule({
    name = "doom-eternal-pointer-confinement",
    match = {
        class = [[^steam_app_782330$]],
        initial_title = [[^DOOMEternal$]],
        fullscreen_state_internal = 2,
    },
    confine_pointer = true,
})

-- # Fix Jetbrain IDEs focus/rerendering problem
window_rule({
    match = {
        class = [[^jetbrains-.*$]],
        float = true,
        title = [[^$|^\s$|^win\d+$]],
    },
    no_initial_focus = true,
})

-- # Give Super+D maximized windows a subtle outline using the theme's colours.
window_rule({
    match = {
        fullscreen_state_internal = 1,
    },
    decorate = true,
    border_size = 2,
})

-- # No shadow for tiled windows (matches windows that are not floating).
window_rule({
    match = {
        float = false,
    },
    no_shadow = true,
})

-- # ######## Workspace rules ########
hl.workspace_rule({
    workspace = [[special:special]],
    gaps_out = 30,
})
-- # TV workspaces are created dynamically by tv_mode scripts only when the TV
-- # output exists. Static rules pin them to a desktop monitor when HDMI-A-2 is
-- # disconnected, which can trap normal app launches on special:tv.

-- # ######## Layer rules ########
layer_rule({
    match = {
        namespace = [[.*]],
    },
    xray = true,
})
-- # layerrule = match:namespace .*, no_anim on
layer_rule({
    match = {
        namespace = [[walker]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[selection]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[overview]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[anyrun]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[indicator.*]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[osk]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[hyprpicker]],
    },
    no_anim = true,
})

layer_rule({
    match = {
        namespace = [[noanim]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[gtk-layer-shell]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[gtk-layer-shell]],
    },
    ignore_alpha = false,
})
layer_rule({
    match = {
        namespace = [[launcher]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[launcher]],
    },
    ignore_alpha = [[0.5]],
})
layer_rule({
    match = {
        namespace = [[notifications]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[notifications]],
    },
    ignore_alpha = [[0.69]],
})
layer_rule({
    match = {
        namespace = [[logout_dialog]],
    },
}) -- wlogout, blur on

-- # ags
layer_rule({
    match = {
        namespace = [[sideleft.*]],
    },
    animation = [[slide left]],
})
layer_rule({
    match = {
        namespace = [[sideright.*]],
    },
    animation = [[slide right]],
})
layer_rule({
    match = {
        namespace = [[session[0-9]*]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[bar[0-9]*]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[bar[0-9]*]],
    },
    ignore_alpha = [[0.6]],
})
layer_rule({
    match = {
        namespace = [[barcorner.*]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[barcorner.*]],
    },
    ignore_alpha = [[0.6]],
})
layer_rule({
    match = {
        namespace = [[dock[0-9]*]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[dock[0-9]*]],
    },
    ignore_alpha = [[0.6]],
})
layer_rule({
    match = {
        namespace = [[indicator.*]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[indicator.*]],
    },
    ignore_alpha = [[0.6]],
})
layer_rule({
    match = {
        namespace = [[overview[0-9]*]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[overview[0-9]*]],
    },
    ignore_alpha = [[0.6]],
})
layer_rule({
    match = {
        namespace = [[cheatsheet[0-9]*]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[cheatsheet[0-9]*]],
    },
    ignore_alpha = [[0.6]],
})
layer_rule({
    match = {
        namespace = [[sideright[0-9]*]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[sideright[0-9]*]],
    },
    ignore_alpha = [[0.6]],
})
layer_rule({
    match = {
        namespace = [[sideleft[0-9]*]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[sideleft[0-9]*]],
    },
    ignore_alpha = [[0.6]],
})
layer_rule({
    match = {
        namespace = [[indicator.*]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[indicator.*]],
    },
    ignore_alpha = [[0.6]],
})
layer_rule({
    match = {
        namespace = [[osk[0-9]*]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[osk[0-9]*]],
    },
    ignore_alpha = [[0.6]],
})

-- # Quickshell
-- # Quickshell: illogical-impulse
layer_rule({
    match = {
        namespace = [[quickshell:.*]],
    },
    blur_popups = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:.*]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:.*]],
    },
    ignore_alpha = [[0.35]],
})
-- # Full-screen wallpaper/desktop canvases, reservation strips, and scrims never need blur.
layer_rule({
    match = {
        namespace = [[quickshell:(background|desktop|bar-reservation|verticalBar-reservation|overviewDismiss|layoutSwitcherDim|softwareDimming|screenCorners|regionSelector|screenshot|lockWindowPusher)]],
    },
    blur = false,
})
layer_rule({
    match = {
        namespace = [[quickshell:(background|desktop|bar-reservation|verticalBar-reservation|overviewDismiss|softwareDimming|onScreenDisplay|drawer)]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:layoutSwitcher]],
    },
    blur = true,
    ignore_alpha = [[0]],
    xray = false,
})
layer_rule({
    match = {
        namespace = [[quickshell:layoutSwitcherDim]],
    },
    animation = [[fade]],
})
layer_rule({
    match = {
        namespace = [[quickshell:bar]],
    },
    animation = [[slide]],
})
layer_rule({
    match = {
        namespace = [[quickshell:actionCenter]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:cheatsheet]],
    },
    animation = [[slide bottom]],
})
layer_rule({
    match = {
        namespace = [[quickshell:dock]],
    },
    animation = [[slide bottom]],
})
layer_rule({
    match = {
        namespace = [[quickshell:screenCorners]],
    },
    animation = [[popin 120%]],
})
layer_rule({
    match = {
        namespace = [[quickshell:lockWindowPusher]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:notificationPopup]],
    },
    animation = [[fade]],
})
layer_rule({
    match = {
        namespace = [[quickshell:overlay]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:overlay]],
    },
    ignore_alpha = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:overview]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:osk]],
    },
    animation = [[slide bottom]],
})
layer_rule({
    match = {
        namespace = [[quickshell:polkit]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:popup]],
    },
    xray = false,
}) -- No weird color for bar tooltips (this in theory should suffice)
layer_rule({
    match = {
        namespace = [[quickshell:popup]],
    },
    ignore_alpha = true,
}) -- No weird color for bar tooltips (but somehow this is necessary)
layer_rule({
    match = {
        namespace = [[quickshell:mediaControls]],
    },
    ignore_alpha = true,
}) -- Same as above
layer_rule({
    match = {
        namespace = [[quickshell:reloadPopup]],
    },
    animation = [[slide]],
})
layer_rule({
    match = {
        namespace = [[quickshell:regionSelector]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:screenshot]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:session]],
    },
    blur = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:session]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:session]],
    },
    ignore_alpha = false,
})
layer_rule({
    match = {
        namespace = [[quickshell:sidebarRight]],
    },
    -- Quickshell animates the right sidebar itself (PanelTransition in SidebarRight.qml).
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:sidebarLeft]],
    },
    -- Quickshell animates the left sidebar itself (PanelTransition in
    -- SidebarLeft.qml). A second compositor slide on the same layer made the
    -- two curves fight and the reveal stutter, so the layer maps instantly.
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:verticalBar]],
    },
    animation = [[slide]],
})
layer_rule({
    match = {
        namespace = [[quickshell:osk]],
    },
    order = -1,
})
-- # Quickshell: waffles
layer_rule({
    match = {
        namespace = [[quickshell:wallpaperSelector]],
    },
    animation = [[slide top]],
})
layer_rule({
    match = {
        namespace = [[quickshell:wNotificationCenter]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:wOnScreenDisplay]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:wStartMenu]],
    },
    no_anim = true,
})
layer_rule({
    match = {
        namespace = [[quickshell:wTaskView]],
    },
    ignore_alpha = false,
})
layer_rule({
    match = {
        namespace = [[quickshell:wTaskView]],
    },
    no_anim = true,
})

-- # Launchers need to be FAST
layer_rule({
    match = {
        namespace = [[gtk4-layer-shell]],
    },
    no_anim = true,
})

-- # ######## Local window rules ########
window_rule({
    match = {
        class = [[^(org\.quickshell)$]],
        title = [[^(Quickshell Calculator)$]],
    },
    float = true,
    size = [[520 760]],
    center = true,
})
window_rule({
    match = {
        class = [[^(org\.quickshell)$]],
        title = [[^(Quickshell Timers)$]],
    },
    float = true,
    size = [[620 560]],
    center = true,
})
window_rule({
    match = {
        class = [[^(org\.quickshell)$]],
        title = [[^(Quickshell System Dashboard)$]],
    },
    float = true,
    size = [[980 760]],
    center = true,
})
window_rule({
    match = {
        class = [[^(kitty|QSHealth)$]],
        title = [[^(Quickshell Health Logs)$]],
    },
    float = true,
    size = [[1100 760]],
    center = true,
})

window_rule({
    match = {
        class = [[^(kitty)$]],
        title = [[^(QSUpdate)$]],
    },
    float = true,
    size = [[1000 750]],
    center = true,
})

-- # Dedicated floating terminal for the top-bar resource monitor button.
window_rule({
    match = {
        class = [[^(btop)$]],
    },
    float = true,
    size = [[1200 800]],
    center = true,
})
-- #windowrule = match:class ^(kitty)$, opacity 0.96

-- # KDE portal dialog
window_rule({
    match = {
        class = [[^(org\.freedesktop\.impl\.portal\.desktop\.kde)$]],
    },
    float = true,
    size = [[1000 725]],
    center = true,
})

-- # GNOME content windows remain opaque for readable text and accurate colours.
window_rule({
    match = {
        class = [[^(org\.gnome\.Nautilus|nautilus|Nautilus)$]],
    },
    opacity = [[1 1]],
})
window_rule({
    match = {
        class = [[^(org\.gnome\.Nautilus|nautilus|Nautilus)$]],
    },
    no_blur = false,
})
window_rule({
    match = {
        title = [[^(Files|Nautilus).*$]],
    },
    opacity = [[1 1]],
})
window_rule({
    match = {
        title = [[^(Files|Nautilus).*$]],
    },
    no_blur = false,
})

-- # Fallback: some GNOME apps report different class names under Wayland.
window_rule({
    match = {
        class = [[^(org\.gnome\..*)$]],
    },
    opacity = [[1 1]],
})
window_rule({
    match = {
        class = [[^(org\.gnome\..*)$]],
    },
    no_blur = false,
})

-- # Keep TV mode fully opaque. These sit after app-specific glass rules so the TV
-- # workspaces stay clean for games/video while normal desktop workspaces blur.
window_rule({
    match = {
        workspace = [[name:special:tv]],
    },
    name = [[tv-main-opaque]],
    no_blur = true,
    opacity = [[1 1]],
})

window_rule({
    match = {
        workspace = [[name:special:tv-app]],
    },
    name = [[tv-app-opaque]],
    no_blur = true,
    opacity = [[1 1]],
})

window_rule({
    match = {
        workspace = 21,
    },
    name = [[tv-landing-opaque]],
    no_blur = true,
    opacity = [[1 1]],
})

-- # Chromium/Brave: keep browser popups square and shadowless.
window_rule({
    match = {
        class = [[^(Brave-browser|brave-browser|Google-chrome|google-chrome|Chromium|chromium|chromium-browser)$]],
        float = true,
    },
    no_shadow = true,
})
window_rule({
    match = {
        class = [[^(Brave-browser|brave-browser|Google-chrome|google-chrome|Chromium|chromium|chromium-browser)$]],
        float = true,
    },
    rounding = false,
})

-- # Chromium menu shells can arrive as anonymous floating windows with empty
-- # class/title. Strip compositor decoration from those too.
window_rule({
    match = {
        class = [[^$]],
        title = [[^$]],
        float = true,
    },
    no_shadow = true,
})
window_rule({
    match = {
        class = [[^$]],
        title = [[^$]],
        float = true,
    },
    rounding = false,
})
window_rule({
    match = {
        class = [[^$]],
        title = [[^$]],
        float = true,
    },
    no_blur = true,
})
