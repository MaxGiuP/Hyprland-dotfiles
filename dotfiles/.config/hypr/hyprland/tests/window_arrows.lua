-- Offline regression tests. No compositor or keyboard input required.
-- Run inside hyprland with lua tests/window_arrows.lua lib.lua
local lib = assert(arg[1], "pass a path to lib.lua")
local left, main, current, active, monitors, actions, cursor_pos
local function monitor(id, x, y, width, height, scale)
    local m = { id=id, name=(id == 0 and 'MON-L' or (id == 1 and 'MON-R' or ('MON-' .. id))), x=x, y=y, width=width, height=height, scale=scale or 1, reserved={top=45} }
    m.active_workspace = { id=id+1, monitor=m, visible=true, members={} }
    table.insert(monitors, m)
    return m
end
local function window(m, addr, x, y, w, h)
    local ws = m.active_special_workspace or m.active_workspace
    local win = { address=addr, at={x=x,y=y}, size={x=w,y=h}, monitor=m, workspace=ws,
                  mapped=true, visible=true, accepts_input=true, floating=false, fullscreen=0 }
    table.insert(ws.members, win)
    return win
end
local function reset()
    actions, monitors = {}, {}
    -- Actual display sizes with vertically offset, side-by-side outputs.
    left = monitor(0, 0, 260, 1920, 1080)
    main = monitor(1, 1920, 0, 2560, 1440)
    current = main
    active = window(main, '0xa', 1928, 53, 1260, 680)
    cursor_pos = { x = 2200, y = 400 }
    hl._quickshell_alive = true
    hl._super_search_cmd = function(op, mon) table.insert(actions, {kind='cmd', args=op .. ':' .. tostring(mon)}) end
end
local function record(kind)
    return function(args) return {kind=kind, args=args} end
end
hl = {
    get_active_window=function() return active end,
    get_active_monitor=function() return current end,
    get_monitors=function() return monitors end,
    get_active_workspace=function(m) return m.active_workspace end,
    get_workspace_windows=function(ws) return ws.members end,
    get_cursor_pos=function() return cursor_pos end,
    exec_cmd=function(cmd) table.insert(actions, {kind='exec_cmd', args=cmd}) end,
    workspace_rule=function(spec) table.insert(actions, {kind='workspace_rule', args=spec}) end,
    config=function(cfg) table.insert(actions, {kind='config', args=cfg}) end,
    dsp={ focus=record('focus'), cursor={move=record('cursor')}, layout=record('layout'), global=record('global'),
          window={swap=record('swap'), move=record('move'), resize=record('resize'), fullscreen_state=record('fullscreen_state')} },
    dispatch=function(action)
        table.insert(actions, action)
        local p = action.args
        if action.kind == 'move' and p.workspace then
            for _, m in ipairs(monitors) do
                if tonumber(p.workspace) == m.active_workspace.id or p.workspace == 'name:' .. tostring(m.active_workspace.name) then
                    active.monitor, active.workspace = m, m.active_workspace
                    active.at = {x=m.x+5,y=m.y+55}
                end
            end
        elseif action.kind == 'move' and p.x then
            active.at = {x=p.x,y=p.y}
        elseif action.kind == 'swap' then
            for _, w in ipairs(active.workspace.members) do
                if p.target == 'address:' .. w.address then
                    active.at, w.at = w.at, active.at
                    active.size, w.size = w.size, active.size
                end
            end
        end
    end
}
local h = dofile(lib)
local checks = 0
local function check(name, test)
    reset()
    test()
    checks = checks + 1
    print('ok', name)
end
local function focus(dir) h.focus_and_center_cursor(dir)() end
local function move(dir) h.move_and_center_cursor(dir)() end
local function resize(dir) h.resize_in_direction(dir)() end
local function sent(kind)
    for _, action in ipairs(actions) do
        if action.kind == kind then return action.args end
    end
end
check('offset monitors never count as up/down neighbors', function()
    focus('d')
    assert(#actions == 0, 'Down must not jump to a monitor on the left')
    current,active = left, window(left,'0xb',20,310,700,900)
    focus('u')
    assert(#actions == 0)
end)
check('local window beats monitor and off-axis windows', function()
    active.at = {x=3200,y=53}
    window(main, '0xb', 1928, 53, 1260, 1380)
    window(main, '0xc', 2520, 780, 1230, 650)
    focus('l')
    assert(sent('focus').window == 'address:0xb')
    assert(sent('cursor').x == 2558)
end)
check('uneven tiles in the next column do not count as below', function()
    window(main,'0xb',3200,53,1260,1380)
    focus('d')
    assert(#actions == 0)
end)
check('aim at nearest edge of the next monitor', function()
    local far = window(left,'0xf',0,310,840,900)
    left.active_workspace.last_window = far
    window(left,'0xb',860,310,1050,900)
    focus('l')
    assert(sent('focus').window == 'address:0xb')
end)
check('empty workspace gets cursor without recalling a hidden window', function()
    local stale = window(left,'0xc',0,310,800,900)
    stale.hidden = true
    left.active_workspace.last_window = stale
    focus('l')
    assert(not sent('focus') and sent('cursor').x == 960)
end)
check('blocked windows and floats are never swap targets', function()
    for i, prop in ipairs({'floating','hidden','mapped','visible','accepts_input'}) do
        window(main,'0xb'..i,3200,50,1000,670)[prop] = i <= 2
    end
    window(main,'0xd',3220,50,1200,670)
    move('r')
    assert(sent('swap').target == 'address:0xd' and not sent('move'))
    assert(sent('cursor').x == 3820 and sent('cursor').y == 385)
end)
check('aligned tile before a nearer diagonal tile', function()
    window(main,'0xb',3200,750,60,50)
    window(main,'0xc',3200,50,1200,680)
    move('r')
    assert(sent('swap').target=='address:0xc')
end)
check('guarded workspace transfer at a real screen edge', function()
    move('l')
    local p = sent('move')
    assert(tonumber(p.workspace)==1 and p.follow==false and p.window=='address:0xa')
    assert(sent('focus').window=='address:0xa' and sent('cursor').x < main.x)
end)
check('outer screen edges are stable', function()
    move('r')
    move('u')
    move('d')
    assert(#actions == 0)
end)
check('fullscreen and special workspaces are protected', function()
    active.fullscreen = 2
    move('l')
    resize('u')
    active.fullscreen = 0
    left.active_workspace.has_fullscreen = true
    move('l')
    left.active_workspace.has_fullscreen = false
    left.active_special_workspace = {id=-13, visible=true}
    move('l')
    left.active_special_workspace = nil
    main.active_workspace.special = true
    move('l')
    assert(#actions == 0)
end)
check('no stale focus on a different monitor', function()
    current = left
    move('r')
    resize('d')
    assert(#actions == 0)
end)
check('floating nudges respect panel reservation and avoid transfers', function()
    active.floating = true
    move('u')
    assert(sent('move').y == 45 and not sent('move').workspace)
    actions={}
    active.at.x=2180
    move('l')
    assert(sent('move').x==2116)
end)
check('floating screen edge and pinned guard', function()
    active.floating = true
    active.at.x = main.x
    active.pinned = true
    move('l')
    assert(#actions == 0)
    active.pinned = false
    move('l')
    assert(tonumber(sent('move').workspace)==1)
end)
check('rotated and scaled monitor dimensions', function()
    left.width, left.height, left.scale, left.transform = 2160,3840,2,1
    focus('l')
    assert(sent('cursor').x==960 and sent('cursor').y==800)
end)
check('finer relative resize in each direction', function()
    for dir,delta in pairs({ l={-24,0}, r={24,0}, u={0,-24}, d={0,24} }) do
        actions={}
        resize(dir)
        local p = sent('resize')
        assert(p.relative and p.x == delta[1] and p.y == delta[2] and #actions==1)
    end
end)
check('oversized floating windows never jump in the opposite direction', function()
    active.floating = true
    active.size.x = main.width + 120
    move('r')
    assert(#actions == 0)
end)
check('named workspaces are never parsed as relative offsets', function()
    left.active_workspace.id = -1340
    left.active_workspace.name = 'stage'
    move('l')
    assert(sent('move').workspace == 'name:stage')
end)
check('sleeping and mirrored displays are ignored', function()
    left.dpms_status = false
    move('l')
    focus('l')
    left.dpms_status = true
    left.is_mirror = true
    move('l')
    focus('l')
    assert(#actions == 0)
end)
check('an active special workspace never leaks into another monitor', function()
    main.active_special_workspace = {id=-99, visible=true, members={}, special=true}
    active = window(main, '0xe', 2000, 140, 800, 500)
    focus('l')
    move('l')
    assert(#actions == 0)
end)
check('vertical monitor transfer works with negative coordinates', function()
    local above = monitor(2,1920,-1080,1920,1080)
    move('u')
    assert(tonumber(sent('move').workspace) == above.active_workspace.id)
end)
check('toggle_split_orientation adapts to active workspace layout', function()
    h.toggle_split_orientation()()
    assert(sent('layout') == 'togglesplit')
    actions = {}
    main.active_workspace.tiled_layout = 'master'
    h.toggle_split_orientation()()
    assert(sent('layout') == 'orientationcycle left top')
    actions = {}
    main.active_workspace.tiled_layout = 'scrolling'
    h.toggle_split_orientation()()
    assert(sent('layout') == 'colresize +conf')
end)
check('swap_split_siblings adapts to active workspace layout', function()
    h.swap_split_siblings()()
    assert(sent('layout') == 'swapsplit')
    actions = {}
    main.active_workspace.tiled_layout = 'master'
    h.swap_split_siblings()()
    assert(sent('layout') == 'swapwithmaster')
end)
check('workspace_slot resolves bank in-process with zero shell spawns', function()
    local spawned = false
    hl.exec_cmd = function() spawned = true end
    main.active_workspace.id = 2
    active.workspace = main.active_workspace
    h.workspace_slot('focus', 4)()
    assert(not spawned and sent('focus').workspace == '4')
    actions = {}
    h.workspace_slot('move', 7)()
    assert(not spawned and sent('move').workspace == '7' and sent('move').follow == nil)
    actions = {}
    main.active_workspace.id = 12
    active.workspace = main.active_workspace
    h.workspace_slot('focus', 4)()
    assert(not spawned and sent('focus').workspace == '14')
    actions = {}
    h.workspace_slot('move', 7)()
    assert(not spawned and sent('move').workspace == '17' and sent('move').follow == nil)
    hl.exec_cmd = function(cmd) table.insert(actions, {kind='exec_cmd', args=cmd}) end
end)
check('super_search clean tap prewarms on press and toggles on release', function()
    cursor_pos = { x = 500, y = 600 }
    h.super_search_press()()
    assert(#actions == 1 and actions[1].kind == 'cmd' and actions[1].args == 'prewarm:MON-L')
    actions = {}
    h.super_search_release()()
    assert(#actions == 1 and actions[1].kind == 'cmd' and actions[1].args == 'toggle:MON-L')
end)
check('super_search cancel suppresses release toggle', function()
    h.super_search_press()()
    actions = {}
    h.super_search_cancel()()
    h.super_search_release()()
    assert(#actions == 0)
end)
check('super_search cursor drag over 12px suppresses release toggle', function()
    cursor_pos = { x = 2200, y = 400 }
    h.super_search_press()()
    actions = {}
    cursor_pos = { x = 2213, y = 400 }
    h.super_search_release()()
    assert(#actions == 0)
end)
check('super_search falls back to script when quickshell is not alive', function()
    hl._quickshell_alive = false
    cursor_pos = { x = 2200, y = 400 }
    h.super_search_press()()
    assert(#actions == 0)
    h.super_search_release()()
    assert(#actions == 1 and actions[1].kind == 'exec_cmd' and actions[1].args:find('super_search_menu%.sh') and actions[1].args:find('fallback'))
end)
check('cycle_workspace_layout cycles dwindle -> master -> scrolling in-process', function()
    main.active_workspace.tiled_layout = 'dwindle'
    h.cycle_workspace_layout(false)()
    assert(sent('fullscreen_state').action == 'unset')
    assert(sent('workspace_rule').layout == 'master')
    assert(sent('config').master.orientation == 'left')
    actions = {}
    main.active_workspace.tiled_layout = 'master'
    h.cycle_workspace_layout(false)()
    assert(sent('workspace_rule').layout == 'scrolling')
    actions = {}
    main.active_workspace.tiled_layout = 'scrolling'
    h.cycle_workspace_layout(false)()
    assert(sent('workspace_rule').layout == 'dwindle')
end)
check('global_or_exec dispatches global when alive and falls back when dead', function()
    hl._quickshell_alive = true
    h.global_or_exec('quickshell:regionScreenshot', 'fallback-cmd')()
    assert(#actions == 1 and actions[1].kind == 'global' and actions[1].args == 'quickshell:regionScreenshot')
    actions = {}
    hl._quickshell_alive = false
    h.global_or_exec('quickshell:regionScreenshot', 'fallback-cmd')()
    assert(#actions == 1 and actions[1].kind == 'exec_cmd' and actions[1].args == 'fallback-cmd')
end)
check('adjust_zoom clamps to [1.0, 3.0] and updates cursor zoom in-process', function()
    h.reset_zoom_state()
    h.adjust_zoom(-0.4)()
    assert(sent('config').cursor.zoom_factor == 1.0)
    actions = {}
    h.adjust_zoom(0.4)()
    assert(sent('config').cursor.zoom_factor == 1.4)
    for _ = 1, 10 do
        actions = {}
        h.adjust_zoom(0.4)()
    end
    assert(sent('config').cursor.zoom_factor == 3.0)
    h.reset_zoom_state()
end)
print(checks .. ' arrow checks passed')
