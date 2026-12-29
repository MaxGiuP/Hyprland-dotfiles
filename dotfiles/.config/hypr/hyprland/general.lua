local h = require("hyprland.lib")

-- Monitor config
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

hl.gesture({ fingers = 3, direction = "swipe", action = "move" })
hl.gesture({ fingers = 3, direction = "pinch", action = "float" })
hl.gesture({ fingers = 4, direction = "horizontal", action = "workspace" })
hl.gesture({
    fingers = 4,
    direction = "up",
    action = function()
        hl.dispatch(hl.dsp.global("quickshell:overviewWorkspacesToggle"))
    end,
})
hl.gesture({
    fingers = 4,
    direction = "down",
    action = function()
        hl.dispatch(hl.dsp.global("quickshell:overviewWorkspacesClose"))
    end,
})

hl.config({
    gestures = {
        workspace_swipe_distance = 700,
        workspace_swipe_cancel_ratio = 0.2,
        workspace_swipe_min_speed_to_force = 5,
        workspace_swipe_direction_lock = true,
        workspace_swipe_direction_lock_threshold = 10,
        workspace_swipe_create_new = true,
    },
    general = {
        gaps_in = 4,
        gaps_out = 5,
        gaps_workspaces = 20,
        border_size = 1,
        col = {
            active_border = "rgba(0DB7D455)",
            inactive_border = "rgba(31313600)",
        },
        resize_on_border = true,
        no_focus_fallback = true,
        allow_tearing = true,
        snap = {
            enabled = true,
            window_gap = 4,
            monitor_gap = 5,
            respect_gaps = true,
        },
    },
    dwindle = {
        preserve_split = true,
        smart_split = false,
        smart_resizing = true,
        force_split = 0,
        use_active_for_splits = true,
        precise_mouse_move = false,
    },
    decoration = {
        rounding_power = 2.6,
        rounding = 18,
        blur = {
            enabled = true,
            xray = true,
            special = false,
            new_optimizations = true,
            size = 7,
            passes = 3,
            brightness = 1.0,
            noise = 0.018,
            contrast = 0.93,
            vibrancy = 0.28,
            vibrancy_darkness = 0.22,
            popups = true,
            popups_ignorealpha = 0.6,
            input_methods = true,
            input_methods_ignorealpha = 0.8,
        },
        shadow = {
            enabled = true,
            range = 24,
            offset = {0, 3},
            render_power = 3,
            color = "rgba(00000034)",
            color_inactive = "rgba(0000001c)",
        },
        dim_inactive = true,
        dim_strength = 0.045,
        dim_special = 0.16,
    },
    group = {
        groupbar = {
            font_family = "Google Sans Flex",
            font_size = 11,
            font_weight_active = 600,
            font_weight_inactive = 450,
            height = 22,
            indicator_height = 3,
            rounding = 8,
            rounding_power = 2.6,
            gaps_in = 4,
            gaps_out = 4,
        },
    },
    animations = {
        enabled = true,
        workspace_wraparound = true,
    },
    input = {
        kb_layout = "it,de",
        kb_options = "grp:alt_altgr_toggle",
        numlock_by_default = true,
        repeat_delay = 250,
        repeat_rate = 35,
        follow_mouse = 1,
        mouse_refocus = true,
        follow_mouse_threshold = 0,
        off_window_axis_events = 2,
        touchpad = {
            natural_scroll = true,
            disable_while_typing = true,
            clickfinger_behavior = true,
            scroll_factor = 0.5,
        },
    },
    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        vrr = 2, -- Adaptive sync for fullscreen apps on supported outputs.
        mouse_move_enables_dpms = true,
        key_press_enables_dpms = true,
        animate_manual_resizes = false,
        animate_mouse_windowdragging = false,
        enable_swallow = false,
        swallow_regex = "(foot|kitty|allacritty|Alacritty)",
        on_focus_under_fullscreen = 2,
        allow_session_lock_restore = true,
        session_lock_xray = true,
        -- Capture the launch workspace before a slow app maps its first window.
        initial_workspace_tracking = 1,
        initial_workspace_token_timeout = 60,
        -- Background apps may demand attention without taking keyboard focus.
        focus_on_activate = false,
    },
    render = {
        direct_scanout = 1,
    },
    binds = {
        scroll_event_delay = 0,
        hide_special_on_workspace_change = true,
    },
    cursor = {
        zoom_factor = 1,
        zoom_rigid = false,
        hotspot_padding = 1,
        no_warps = true,
    },
})

hl.curve("caelestiaSpring", { type = "bezier", points = { {0.05, 0.88}, {0.10, 1.03} } })
hl.curve("caelestiaMove", { type = "bezier", points = { {0.08, 0.92}, {0.14, 1.02} } })
hl.curve("caelestiaDecel", { type = "bezier", points = { {0.05, 0.82}, {0.08, 1.00} } })
hl.curve("snappyWorkspace", { type = "bezier", points = { {0.04, 0.94}, {0.09, 1.00} } })
hl.curve("expressiveFastSpatial", { type = "bezier", points = { {0.42, 1.67}, {0.21, 0.90} } })
hl.curve("expressiveSlowSpatial", { type = "bezier", points = { {0.39, 1.29}, {0.35, 0.98} } })
hl.curve("expressiveDefaultSpatial", { type = "bezier", points = { {0.38, 1.21}, {0.22, 1.00} } })
hl.curve("emphasizedDecel", { type = "bezier", points = { {0.05, 0.70}, {0.10, 1.00} } })
hl.curve("emphasizedAccel", { type = "bezier", points = { {0.30, 0.00}, {0.80, 0.15} } })
hl.curve("standardDecel", { type = "bezier", points = { {0.00, 0.00}, {0.00, 1.00} } })
hl.curve("menu_decel", { type = "bezier", points = { {0.10, 1.00}, {0.00, 1.00} } })
hl.curve("menu_accel", { type = "bezier", points = { {0.38, 0.04}, {0.85, 0.12} } })
hl.curve("windowMorph", { type = "bezier", points = { {0.30, 0.07}, {0.16, 1.00} } })
hl.curve("windowFadeIn", { type = "bezier", points = { {0.10, 0.85}, {0.20, 1.00} } })
hl.curve("windowFadeOut", { type = "bezier", points = { {0.55, 0.00}, {0.88, 0.45} } })

hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.6, bezier = "windowMorph", style = "popin" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 3.6, bezier = "windowMorph", style = "popin" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3.6, bezier = "windowMorph", style = "slide" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 2.0, bezier = "windowFadeIn" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 3.6, bezier = "windowFadeOut" })
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 2.2, bezier = "standardDecel" })
hl.animation({ leaf = "fadeDim", enabled = true, speed = 2.2, bezier = "standardDecel" })
hl.animation({ leaf = "fadeShadow", enabled = true, speed = 2.2, bezier = "standardDecel" })
hl.animation({ leaf = "fadePopupsIn", enabled = true, speed = 2.0, bezier = "menu_decel" })
hl.animation({ leaf = "fadePopupsOut", enabled = true, speed = 1.5, bezier = "menu_accel" })
hl.animation({ leaf = "border", enabled = true, speed = 2.5, bezier = "standardDecel" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 2.5, bezier = "menu_decel", style = "popin 94%" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.8, bezier = "menu_accel", style = "popin 95%" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 2.0, bezier = "menu_decel" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.6, bezier = "menu_accel" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 2.1, bezier = "snappyWorkspace", style = "slide" })
hl.animation({ leaf = "workspacesIn", enabled = true, speed = 2.1, bezier = "snappyWorkspace", style = "slide" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 2.1, bezier = "snappyWorkspace", style = "slide" })
hl.animation({ leaf = "specialWorkspaceIn", enabled = true, speed = 2.0, bezier = "snappyWorkspace", style = "slidevert" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 1.5, bezier = "emphasizedAccel", style = "slidevert" })
hl.animation({ leaf = "zoomFactor", enabled = true, speed = 2.8, bezier = "caelestiaDecel" })

-- Dynamic monitor layout, workspace banks, and dual-touchscreen binding.
-- Replaces hardcoded DP-1/HDMI-A-1/HDMI-A-2 assignments so the shell adapts
-- automatically to laptops, ASUS ZenBook Duo (eDP-1 + eDP-2), and desktops.
local function sync_monitors(initial)
    local home = os.getenv("HOME") or ""
    local flag = initial and " --focus-initial" or ""
    hl.exec_cmd("python3 " .. string.format("%q", home .. "/.config/hypr/hyprland/scripts/sync_monitors.py") .. flag)
end

hl.on("hyprland.start", function()
    sync_monitors(true)
end)

hl.on("config.reloaded", function()
    sync_monitors(false)
end)
