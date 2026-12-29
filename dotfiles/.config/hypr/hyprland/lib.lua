local M = {}

local HOME = os.getenv("HOME") or ""

function M.qs_config()
    return rawget(_G, "QS_CONFIG") or "ii"
end

function M.expand(value)
    value = tostring(value or "")
    value = value:gsub("%$qsConfig", M.qs_config())
    value = value:gsub("%$HOME", HOME)
    value = value:gsub("^~", HOME)
    return value
end

local function shell_quote(value)
    value = M.expand(value)
    return "'" .. value:gsub("'", "'\\''") .. "'"
end

local function bridge_dispatch(name, params)
    local cmd = shell_quote(HOME .. "/.config/hypr/hyprland/scripts/hypr_dispatch.sh") .. " " .. shell_quote(name)
    if params ~= "" then
        cmd = cmd .. " " .. shell_quote(params)
    end
    return hl.dsp.exec_cmd(cmd)
end

local function numeric_pair(params)
    local x, y = params:match("^%s*([+-]?%d+)%s+([+-]?%d+)%s*$")
    if not x then
        return nil
    end
    return tonumber(x), tonumber(y)
end

local function fullscreen_state_params(params)
    local internal, client, action = params:match("^%s*([+-]?%d+)%s+([+-]?%d+)%s*(%a*)%s*$")
    if not internal then
        return nil
    end
    if action == "" then
        action = nil
    elseif action ~= "set" and action ~= "unset" and action ~= "toggle" then
        return nil
    end
    return tonumber(internal), tonumber(client), action
end

local workspace_chord = {
    workspace_id = nil,
    monitor = nil,
    captured_at = 0,
}

local function current_workspace_context()
    local workspace = hl.get_active_workspace()
    local monitor = nil

    if workspace then
        monitor = workspace.monitor
    end

    if not monitor then
        monitor = hl.get_active_monitor()
    end

    if (not workspace) and monitor then
        workspace = monitor.active_workspace
    end

    if not workspace or not workspace.id or workspace.id <= 0 then
        return nil, monitor
    end

    return workspace.id, monitor
end

local function vector_xy(value)
    if type(value) ~= "table" then
        return nil, nil
    end

    return tonumber(value.x or value[1]), tonumber(value.y or value[2])
end

-- Window coordinates are logical goal positions. Monitor dimensions are raw
-- mode pixels, so account for rotation and scaling before comparing edges.
local function monitor_box(monitor)
    if not monitor then return end
    local w, h = monitor.width, monitor.height
    if (monitor.transform or 0) % 2 == 1 then w, h = h, w end
    local scale = math.max(0.1, monitor.scale or 1)
    return { x = monitor.x, y = monitor.y, w = math.floor(w / scale), h = math.floor(h / scale) }
end

local function window_box(window)
    if not window then return end
    local x, y = vector_xy(window.at)
    local w, h = vector_xy(window.size)
    if x and y and w and h and w > 0 and h > 0 then
        return { x = x, y = y, w = w, h = h }
    end
end

local function center_cursor(box)
    if not box then return end
    hl.dispatch(hl.dsp.cursor.move({
        x = math.floor(box.x + box.w / 2),
        y = math.floor(box.y + box.h / 2),
    }))
end

local function axis(box, horizontal)
    if horizontal then return box.x, box.x + box.w, box.y, box.y + box.h end
    return box.y, box.y + box.h, box.x, box.x + box.w
end

-- Prefer an adjacent edge with a shared span. Comparing only the centers
-- makes a taller screen on the right look like a screen above or below.
local function distance(source, candidate, direction, allow_overlap)
    if not source or not candidate then return end
    local horizontal = direction == "l" or direction == "r"
    local forward = direction == "r" or direction == "d"
    local a, b, lo, hi = axis(source, horizontal)
    local c, d, low, high = axis(candidate, horizontal)
    if math.min(hi, high) <= math.max(lo, low) then return end
    local gap = forward and c - b or a - d
    local across = math.abs(lo + hi - low - high) / 2
    if gap < -1 then
        -- Overlapping floating windows still need directional focus.
        local along = (c + d - a - b) / 2 * (forward and 1 or -1)
        if not allow_overlap or along <= 0 or along < across then return end
        gap = along
    end
    return math.max(0, gap), across
end

local function adjacent_monitor(monitor, direction)
    local origin = monitor_box(monitor)
    local best, best_gap, best_offset
    for _, candidate in ipairs(hl.get_monitors()) do
        if candidate.id ~= monitor.id and not candidate.is_mirror
            and candidate.enabled ~= false and candidate.dpms_status ~= false then
            local gap, offset = distance(origin, monitor_box(candidate), direction)
            if gap and (not best or gap < best_gap or (gap == best_gap and offset < best_offset)) then
                best, best_gap, best_offset = candidate, gap, offset
            end
        end
    end
    return best
end

local function selectable(window, monitor, workspace)
    return window and window.mapped and not window.hidden and window.visible and window.accepts_input
        and window.monitor and window.monitor.id == monitor.id
        and window.workspace and window.workspace.id == workspace.id
end

local function nearest_window(origin, monitor, workspace, direction, tiled_only)
    local box = window_box(origin)
    local best, best_gap, best_offset
    for _, candidate in ipairs(hl.get_workspace_windows(workspace)) do
        if candidate.address ~= origin.address and selectable(candidate, monitor, workspace)
            and not (tiled_only and (candidate.floating or candidate.pinned)) then
            local gap, offset = distance(box, window_box(candidate), direction, origin.floating or candidate.floating)
            if gap and (not best or gap < best_gap or (gap == best_gap and offset < best_offset)
                or (gap == best_gap and offset == best_offset and candidate.address < best.address)) then
                best, best_gap, best_offset = candidate, gap, offset
            end
        end
    end
    return best
end

local function focus_window(window)
    hl.dispatch(hl.dsp.focus({ window = "address:" .. window.address }))
    center_cursor(window_box(window))
end

local function visible_workspace(monitor)
    return monitor and (monitor.active_special_workspace or monitor.active_workspace)
end

function M.focus_and_center_cursor(direction)
    return function()
        local monitor = hl.get_active_monitor()
        local source = hl.get_active_window()
        local workspace = visible_workspace(monitor)
        if not workspace or not workspace.visible then return end
        -- Empty workspaces can briefly report a stale window from the last monitor.
        if not selectable(source, monitor, workspace) then source = nil end
        if source and not workspace.has_fullscreen then
            local target = nearest_window(source, monitor, workspace, direction, false)
            if target then return focus_window(target) end
        end
        if workspace.special then return end
        local other = adjacent_monitor(monitor, direction)
        local dest = visible_workspace(other)
        if not dest or not dest.visible then return end
        local target = dest.fullscreen_window
        if not target and source then target = nearest_window(source, other, dest, direction, false) end
        if not target then target = dest.last_window end
        if selectable(target, other, dest) then return focus_window(target) end
        -- Moving the cursor to a genuinely empty screen avoids recalling a
        -- hidden workspace through a focus-monitor dispatcher.
        center_cursor(monitor_box(other))
    end
end

local function movable_window()
    local monitor = hl.get_active_monitor()
    local workspace = visible_workspace(monitor)
    local window = hl.get_active_window()
    if workspace and workspace.visible and not workspace.has_fullscreen
        and selectable(window, monitor, workspace) and (window.fullscreen or 0) == 0
        and not window.pinned then
        return window, monitor, workspace
    end
end

local function nudge_float(window, monitor, direction)
    local box, screen = window_box(window), monitor_box(monitor)
    if not box then return true end
    local reserve = monitor.reserved or {}
    local horizontal = direction == "l" or direction == "r"
    local forward = direction == "r" or direction == "d"
    local pos = horizontal and box.x or box.y
    local min = horizontal and screen.x + (reserve.left or 0) or screen.y + (reserve.top or 0)
    local max = horizontal and screen.x + screen.w - (reserve.right or 0) - box.w
        or screen.y + screen.h - (reserve.bottom or 0) - box.h
    -- An oversized/off-screen window must never jump in the opposite direction.
    if max < min then return true end
    if (forward and pos >= max) or (not forward and pos <= min) then return false end
    local next_pos = forward and math.min(pos + 64, max) or math.max(pos - 64, min)
    local x, y = horizontal and next_pos or box.x, horizontal and box.y or next_pos
    hl.dispatch(hl.dsp.window.move({ x = x, y = y, window = "address:" .. window.address }))
    center_cursor(window_box(window))
    return true
end

function M.move_and_center_cursor(direction)
    return function()
        local window, monitor, workspace = movable_window()
        if not window then return end
        local selector = "address:" .. window.address
        if window.floating then
            if nudge_float(window, monitor, direction) then return end
        else
            local target = nearest_window(window, monitor, workspace, direction, true)
            if target then
                hl.dispatch(hl.dsp.window.swap({ window = selector, target = "address:" .. target.address }))
                center_cursor(window_box(window))
                return
            end
        end

        -- A deliberate step beyond the edge can transfer to an adjacent
        -- normal workspace. Never use movewindow mon: for XWayland games.
        if workspace.special then return end
        local other = adjacent_monitor(monitor, direction)
        local dest = visible_workspace(other)
        if not dest or not dest.visible or dest.special or other.active_special_workspace
            or dest.has_fullscreen or not dest.id then return end
        -- Negative workspace IDs would otherwise be parsed as relative moves.
        local workspace_selector = dest.id > 0 and tostring(dest.id) or ("name:" .. dest.name)
        hl.dispatch(hl.dsp.window.move({ window = selector, workspace = workspace_selector, follow = false }))
        if window.workspace and window.workspace.id == dest.id then focus_window(window) end
    end
end

function M.resize_in_direction(direction)
    return function()
        local window = movable_window()
        if not window then return end
        local x = direction == "l" and -24 or direction == "r" and 24 or 0
        local y = direction == "u" and -24 or direction == "d" and 24 or 0
        hl.dispatch(hl.dsp.window.resize({ window = "address:" .. window.address, x = x, y = y, relative = true }))
    end
end

function M.toggle_split_orientation()
    return function()
        local monitor = hl.get_active_monitor()
        local workspace = visible_workspace(monitor) or hl.get_active_workspace()
        local layout = workspace and workspace.tiled_layout or "dwindle"
        if layout == "master" then
            hl.dispatch(hl.dsp.layout("orientationcycle left top"))
        elseif layout == "scrolling" then
            hl.dispatch(hl.dsp.layout("colresize +conf"))
        else
            hl.dispatch(hl.dsp.layout("togglesplit"))
        end
    end
end

function M.swap_split_siblings()
    return function()
        local monitor = hl.get_active_monitor()
        local workspace = visible_workspace(monitor) or hl.get_active_workspace()
        local layout = workspace and workspace.tiled_layout or "dwindle"
        if layout == "master" then
            hl.dispatch(hl.dsp.layout("swapwithmaster"))
        else
            hl.dispatch(hl.dsp.layout("swapsplit"))
        end
    end
end

local super_search = {
    armed = false,
    start_x = nil,
    start_y = nil,
    target_monitor = nil,
    seq = 0,
}

local function send_super_search_cmd(op, mon_name)
    if hl and type(hl._super_search_cmd) == "function" then
        hl._super_search_cmd(op, mon_name)
        return true
    end
    if type(io) ~= "table" or type(io.open) ~= "function" then
        return false
    end
    super_search.seq = super_search.seq + 1
    local runtime_dir = (type(os) == "table" and os.getenv and os.getenv("XDG_RUNTIME_DIR")) or "/tmp"
    local f = io.open(runtime_dir .. "/hyprland-super-search/cmd", "w")
    if not f then
        return false
    end
    local ts = (type(os) == "table" and type(os.time) == "function" and os.time()) or 0
    local seq = string.format("%d-%d", ts, super_search.seq)
    f:write(seq .. "\t" .. tostring(op) .. "\t" .. tostring(mon_name or "") .. "\n")
    f:close()
    return true
end

local function monitor_at_point(cx, cy)
    if type(cx) ~= "number" or type(cy) ~= "number" then
        return nil
    end
    for _, m in ipairs((hl and hl.get_monitors and hl.get_monitors()) or {}) do
        if not m.is_mirror and m.enabled ~= false and m.dpms_status ~= false then
            local box = monitor_box(m)
            if box and cx >= box.x and cx < (box.x + box.w) and cy >= box.y and cy < (box.y + box.h) then
                return m
            end
        end
    end
    return nil
end

local function quickshell_overview_alive()
    if hl and hl._quickshell_alive ~= nil then
        return hl._quickshell_alive == true
    end
    if type(io) ~= "table" or type(io.open) ~= "function" then
        return false
    end
    local runtime_dir = (type(os) == "table" and os.getenv and os.getenv("XDG_RUNTIME_DIR")) or "/tmp"
    local f = io.open(runtime_dir .. "/hyprland-super-search/qs-pid", "r")
    if not f then
        return false
    end
    local raw = f:read("*a") or ""
    f:close()
    local pid = raw:match("^%s*(%d+)%s*$")
    if not pid then
        return false
    end
    local proc = io.open("/proc/" .. pid .. "/stat", "r")
    if not proc then
        return false
    end
    proc:close()
    return true
end

function M.super_search_press()
    return function()
        local cursor = hl and hl.get_cursor_pos and hl.get_cursor_pos() or nil
        local cx, cy = vector_xy(cursor)
        local mon = monitor_at_point(cx, cy) or (hl and hl.get_active_monitor and hl.get_active_monitor() or nil)
        super_search.armed = true
        super_search.start_x = cx
        super_search.start_y = cy
        super_search.target_monitor = mon and mon.name or nil
        if super_search.target_monitor and super_search.target_monitor ~= "" and quickshell_overview_alive() then
            send_super_search_cmd("prewarm", super_search.target_monitor)
        end
    end
end

function M.super_search_cancel()
    return function()
        super_search.armed = false
    end
end

function M.super_search_release()
    return function()
        if not super_search.armed then
            return
        end
        local start_x, start_y, prev_mon = super_search.start_x, super_search.start_y, super_search.target_monitor
        super_search.armed = false
        local cursor = hl and hl.get_cursor_pos and hl.get_cursor_pos() or nil
        local cx, cy = vector_xy(cursor)
        if start_x and start_y and cx and cy and (math.abs(cx - start_x) > 12 or math.abs(cy - start_y) > 12) then
            return
        end
        local mon = monitor_at_point(cx, cy) or (hl and hl.get_active_monitor and hl.get_active_monitor() or nil)
        local mon_name = (mon and mon.name) or prev_mon or ""
        if quickshell_overview_alive() and send_super_search_cmd("toggle", mon_name) then
            return
        end
        hl.exec_cmd(shell_quote(HOME .. "/.config/hypr/hyprland/scripts/super_search_menu.sh") .. " fallback")
    end
end

function M.cycle_workspace_layout(reverse)
    return function()
        local layouts = { "dwindle", "master", "scrolling" }
        local mon = hl and hl.get_active_monitor and hl.get_active_monitor() or nil
        local ws = visible_workspace(mon) or (hl and hl.get_active_workspace and hl.get_active_workspace() or nil)
        local current = (ws and ws.tiled_layout) or "dwindle"
        if current == "scroller" then
            current = "scrolling"
        end
        local idx = 1
        local found = false
        for i, name in ipairs(layouts) do
            if name == current then
                idx = i
                found = true
                break
            end
        end
        local next_layout = layouts[1]
        if found then
            local step = reverse and -1 or 1
            next_layout = layouts[((idx - 1 + step + #layouts) % #layouts) + 1]
        end
        if hl and hl.dispatch and hl.dsp and hl.dsp.window and hl.dsp.window.fullscreen_state then
            hl.dispatch(hl.dsp.window.fullscreen_state({ internal = 0, client = 0, action = "unset" }))
        end
        if ws and ws.id and hl and hl.workspace_rule then
            hl.workspace_rule({ workspace = tostring(ws.id), layout = next_layout })
        end
        if hl and hl.config then
            if next_layout == "dwindle" then
                hl.config({ dwindle = { force_split = 0 } })
            elseif next_layout == "master" then
                hl.config({ master = { orientation = "left", smart_resizing = true } })
            end
        end
        if hl and hl.exec_cmd then
            local label = next_layout:sub(1, 1):upper() .. next_layout:sub(2)
            hl.exec_cmd("notify-send 'Workspace layout' '" .. label .. "' -t 1500 -a 'Shell'")
        end
    end
end

function M.global_or_exec(shortcut_name, fallback_cmd)
    return function()
        if quickshell_overview_alive() and hl and hl.dispatch and hl.dsp and hl.dsp.global then
            hl.dispatch(hl.dsp.global(shortcut_name))
            return
        end
        if fallback_cmd and fallback_cmd ~= "" and hl and hl.exec_cmd then
            hl.exec_cmd(M.expand(fallback_cmd))
        end
    end
end

local current_zoom_factor = 1.0

function M.reset_zoom_state()
    current_zoom_factor = 1.0
end

function M.adjust_zoom(delta)
    delta = tonumber(delta) or 0
    return function()
        local next_zoom = math.max(1.0, math.min(3.0, current_zoom_factor + delta))
        next_zoom = math.floor(next_zoom * 100 + 0.5) / 100
        current_zoom_factor = next_zoom
        if hl and hl.config then
            local ok = pcall(hl.config, { cursor = { zoom_factor = next_zoom } })
            if ok then
                return
            end
        end
        if hl and hl.exec_cmd then
            hl.exec_cmd("hyprctl keyword cursor:zoom_factor " .. tostring(next_zoom))
        end
    end
end

function M.capture_workspace_chord()
    return function()
        local workspace_id, monitor = current_workspace_context()
        workspace_chord.workspace_id = workspace_id
        workspace_chord.monitor = monitor
        workspace_chord.captured_at = os.clock()
    end
end

function M.clear_workspace_chord()
    return function()
        workspace_chord.workspace_id = nil
        workspace_chord.monitor = nil
        workspace_chord.captured_at = 0
    end
end

function M.workspace_slot(mode, slot)
    slot = tonumber(slot)

    return function()
        if not slot or slot < 1 or slot > 10 then
            return
        end

        local ws_id = nil
        if mode == "move" or mode == "move-follow" then
            local win = hl.get_active_window and hl.get_active_window() or nil
            if win and win.workspace and win.workspace.id and win.workspace.id >= 1 then
                ws_id = win.workspace.id
            end
        else
            local mon = hl.get_active_monitor and hl.get_active_monitor() or nil
            local ws = mon and mon.active_workspace or nil
            if ws and ws.id and ws.id >= 1 then
                ws_id = ws.id
            end
        end

        if not ws_id or ws_id < 1 then
            ws_id = current_workspace_context()
        end
        if (not ws_id or ws_id < 1) and workspace_chord.workspace_id and workspace_chord.workspace_id >= 1 then
            ws_id = workspace_chord.workspace_id
        end

        if ws_id and ws_id >= 1 then
            local base = math.floor((ws_id - 1) / 10) * 10
            local target_num = base + slot
            local target = tostring(target_num)
            if mode == "focus" then
                if workspace_chord.workspace_id then
                    workspace_chord.workspace_id = target_num
                end
                hl.dispatch(hl.dsp.focus({ workspace = target }))
                return
            elseif mode == "move" then
                hl.dispatch(hl.dsp.window.move({ workspace = target }))
                return
            elseif mode == "move-follow" then
                hl.dispatch(hl.dsp.window.move({ workspace = target, follow = true }))
                return
            end
        end

        hl.exec_cmd(shell_quote(HOME .. "/.config/hypr/hyprland/scripts/workspace_number.sh")
            .. " " .. shell_quote(mode) .. " " .. shell_quote(slot))
    end
end

function M.keyspec(mods, key)
    mods = M.expand(mods or "")
    key = M.expand(key or "")
    if key:lower() == "catchall" then
        return "catchall"
    end
    mods = mods:gsub("%+", " + "):gsub("%s+", " ")
    mods = mods:gsub("^%s+", ""):gsub("%s+$", "")
    if not mods:find("%+") then
        mods = mods:gsub("%s+", " + ")
    end
    mods = mods:gsub("%s+%+%s+", " + ")
    local normalized = {}
    local aliases = {
        super = "SUPER",
        ctrl = "CTRL",
        control = "CTRL",
        alt = "ALT",
        shift = "SHIFT",
    }
    for part in mods:gmatch("[^+]+") do
        local modifier = part:gsub("^%s+", ""):gsub("%s+$", "")
        local mapped = aliases[modifier:lower()] or modifier
        if mapped ~= "" then
            table.insert(normalized, mapped)
        end
    end
    mods = table.concat(normalized, " + ")
    if mods == "" then
        return key
    end
    return mods .. " + " .. key
end

function M.dispatcher(name, params, opts)
    name = tostring(name or "")
    params = M.expand(params or "")
    opts = opts or {}

    if name == "exec" then
        local dispatcher, dispatcher_params = params:match("^hyprctl%s+dispatch%s+([%w_]+)%s*(.*)$")
        if dispatcher then
            return M.dispatcher(dispatcher, dispatcher_params, opts)
        end
        return hl.dsp.exec_cmd(params)
    end
    if name == "global" then
        return hl.dsp.global(params)
    end
    if name == "workspace" then
        return hl.dsp.focus({ workspace = params })
    end
    if name == "movefocus" then
        return hl.dsp.focus({ direction = params })
    end
    if name == "focusmonitor" then
        return hl.dsp.focus({ monitor = params })
    end
    if name == "focuswindow" then
        return hl.dsp.focus({ window = params })
    end
    if name == "movetoworkspace" then
        local workspace, window = params:match("^([^,]+),(.+)$")
        if workspace and window then
            return hl.dsp.window.move({ workspace = workspace, window = window, follow = true })
        end
        return hl.dsp.window.move({ workspace = params, follow = true })
    end
    if name == "movetoworkspacesilent" then
        local workspace, window = params:match("^([^,]+),(.+)$")
        if workspace and window then
            return hl.dsp.window.move({ workspace = workspace, window = window })
        end
        return hl.dsp.window.move({ workspace = params })
    end
    if name == "layoutmsg" then
        return hl.dsp.layout(params)
    end
    if name == "togglesplit" or name == "swapsplit" then
        return hl.dsp.layout(name)
    end
    if name == "workspaceopt" then
        if params == "" then
            return hl.dsp.exec_raw(name)
        end
        return hl.dsp.exec_raw(name .. " " .. params)
    end
    if name == "movewindow" and opts.mouse then
        return hl.dsp.window.drag()
    end
    if name == "movewindow" then
        return hl.dsp.window.move({ direction = params })
    end
    if name == "resizewindow" and opts.mouse then
        return hl.dsp.window.resize()
    end
    if name == "resizeactive" then
        local exact_x, exact_y = params:match("^%s*exact%s+([+-]?%d+)%s+([+-]?%d+)%s*$")
        if exact_x then
            return hl.dsp.window.resize({ x = tonumber(exact_x), y = tonumber(exact_y) })
        end

        local x, y = numeric_pair(params)
        if x then
            return hl.dsp.window.resize({ x = x, y = y, relative = true })
        end

        return bridge_dispatch(name, params)
    end
    if name == "killactive" and params == "" then
        return hl.dsp.window.close()
    end
    if name == "togglefloating" then
        return hl.dsp.window.float()
    end
    if name == "fullscreen" then
        local mode = "fullscreen"
        if params == "1" then
            mode = "maximized"
        end
        return hl.dsp.window.fullscreen({ mode = mode })
    end
    if name == "fullscreenstate" then
        local internal, client, action = fullscreen_state_params(params)
        if internal then
            local state = { internal = internal, client = client }
            if action then
                state.action = action
            end
            return hl.dsp.window.fullscreen_state(state)
        end
        return bridge_dispatch(name, params)
    end
    if name == "pin" then
        return hl.dsp.window.pin()
    end
    if name == "togglegroup" then
        return hl.dsp.group.toggle()
    end
    if name == "changegroupactive" then
        return params == "b" and hl.dsp.group.prev() or hl.dsp.group.next()
    end
    if name == "swapwindow" then
        return hl.dsp.window.swap({ direction = params })
    end
    if name == "cyclenext" then
        return hl.dsp.window.cycle_next()
    end
    if name == "bringactivetotop" then
        return hl.dsp.window.bring_to_top()
    end
    if name == "togglespecialworkspace" then
        local special = params
        if special == "" then
            special = nil
        end
        return hl.dsp.workspace.toggle_special(special)
    end
    if name == "closewindow" then
        return hl.dsp.window.close({ window = params })
    end
    if name == "moveworkspacetomonitor" or name == "dpms" then
        if params == "" then
            return hl.dsp.exec_raw(name)
        end
        return hl.dsp.exec_raw(name .. " " .. params)
    end
    if name == "submap" then
        return hl.dsp.submap(params)
    end
    if name == "exit" then
        return hl.dsp.exit()
    end

    return bridge_dispatch(name, params)
end

local function bind_opts(opts)
    return opts or {}
end

local USAGE_MOD_ORDER = { "SUPER", "CTRL", "ALT", "SHIFT" }
local USAGE_MOD_ALIASES = {
    SUPER = "SUPER",
    META = "SUPER",
    WIN = "SUPER",
    CTRL = "CTRL",
    CONTROL = "CTRL",
    ALT = "ALT",
    SHIFT = "SHIFT",
}
local USAGE_SKIP_KEYS = {
    super_l = true,
    super_r = true,
    shift_l = true,
    shift_r = true,
    control_l = true,
    control_r = true,
    alt_l = true,
    alt_r = true,
    catchall = true,
    mouse_up = true,
    mouse_down = true,
}
local USAGE_MAX_SPOOL_BYTES = 262144
local usage_last_logged_at = {}

local function usage_spool_path()
    if type(os) ~= "table" or type(os.getenv) ~= "function" then
        return nil
    end
    local override = os.getenv("II_USAGE_STATE_DIR")
    if override and override ~= "" then
        return override .. "/keybinds.jsonl"
    end
    local xdg_state = os.getenv("XDG_STATE_HOME")
    if xdg_state and xdg_state ~= "" then
        return xdg_state .. "/ii-usage/keybinds.jsonl"
    end
    return HOME .. "/.local/state/ii-usage/keybinds.jsonl"
end

local function usage_canonical_spec(mods, key)
    local key_str = tostring(M.expand(key or "")):gsub("^%s+", ""):gsub("%s+$", "")
    if key_str == "" then
        return nil
    end
    local key_low = key_str:lower()
    if USAGE_SKIP_KEYS[key_low] or key_low:sub(1, 6) == "mouse:" then
        return nil
    end
    local mods_str = tostring(M.expand(mods or "")):gsub("%+", " + ")
    local seen = {}
    local extra = {}
    for token in mods_str:gmatch("[^+%s]+") do
        local up = token:upper()
        local mapped = USAGE_MOD_ALIASES[up]
        if mapped then
            seen[mapped] = true
        elseif up ~= "" and not seen[up] then
            seen[up] = true
            table.insert(extra, up)
        end
    end
    table.sort(extra)
    local ordered = {}
    for _, m in ipairs(USAGE_MOD_ORDER) do
        if seen[m] then
            table.insert(ordered, m)
        end
    end
    for _, m in ipairs(extra) do
        table.insert(ordered, m)
    end
    table.insert(ordered, key_str:upper())
    return table.concat(ordered, " + ")
end

local function usage_should_track(opts)
    if rawget(_G, "II_USAGE_DISABLE_KEYBIND_LOG") == true then
        return false
    end
    if type(opts) ~= "table" then
        return true
    end
    if opts.release or opts.non_consuming or opts.ignore_mods or opts.mouse then
        return false
    end
    return true
end

local function usage_json_escape(value)
    return tostring(value or ""):gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("[\r\n\t]", " ")
end

local function usage_record_keybind(canonical_spec, is_repeating)
    if not canonical_spec or rawget(_G, "II_USAGE_DISABLE_KEYBIND_LOG") == true then
        return
    end
    if type(os) ~= "table" or type(os.time) ~= "function" then
        return
    end
    if type(io) ~= "table" or type(io.open) ~= "function" then
        return
    end
    local now = os.time()
    if is_repeating then
        local prev = usage_last_logged_at[canonical_spec]
        if prev and (now - prev) < 2 then
            return
        end
    end
    usage_last_logged_at[canonical_spec] = now
    local path = usage_spool_path()
    if not path then
        return
    end
    pcall(function()
        local f = io.open(path, "a")
        if not f then
            return
        end
        local pos = f:seek("end")
        if pos and pos > USAGE_MAX_SPOOL_BYTES then
            f:close()
            os.rename(path, path .. ".1")
            f = io.open(path, "a")
            if not f then
                return
            end
        end
        f:write(string.format('{"ts":%d,"spec":"%s"}\n', now, usage_json_escape(canonical_spec)))
        f:close()
    end)
end

function M.bind(mods, key, dispatcher, params, opts)
    opts = opts or {}
    local options = bind_opts(opts)
    local spec = M.keyspec(mods, key)
    local track = usage_should_track(options)
    local canonical_spec = track and usage_canonical_spec(mods, key) or nil
    local is_repeating = options.repeating == true

    if type(dispatcher) == "function" then
        if canonical_spec then
            local orig = dispatcher
            return hl.bind(spec, function(...)
                usage_record_keybind(canonical_spec, is_repeating)
                return orig(...)
            end, options)
        end
        return hl.bind(spec, dispatcher, options)
    end

    if canonical_spec and type(io) == "table" and type(io.open) == "function" and hl and hl.bind then
        pcall(hl.bind, spec, function()
            usage_record_keybind(canonical_spec, is_repeating)
        end, {
            non_consuming = true,
            transparent = true,
            locked = options.locked,
        })
    end
    return hl.bind(spec, M.dispatcher(dispatcher, params, opts), options)
end

function M.exec_on_start(cmd)
    hl.on("hyprland.start", function()
        hl.exec_cmd(M.expand(cmd))
    end)
end

function M.window_rule(spec)
    return hl.window_rule(spec)
end

function M.layer_rule(spec)
    return hl.layer_rule(spec)
end

return M
