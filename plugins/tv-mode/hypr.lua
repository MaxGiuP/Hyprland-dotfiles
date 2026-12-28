-- TV mode plugin runtime rules (loaded only when 'tv-mode' is enabled).
hl.on("hyprland.start", function()
    hl.exec_cmd("systemctl --user start tv-mode-daemon.service")
end)

-- Optional dedicated TV output rule (no-op if HDMI-A-2 is not connected).
hl.monitor({ output = "HDMI-A-2", mode = "preferred", position = "auto-right", scale = 1 })

-- Keep TV workspaces completely opaque for games and video playback.
hl.window_rule({
    match = { workspace = [[name:special:tv]] },
    name = [[tv-main-opaque]],
    no_blur = true,
    opacity = [[1 1]],
})

hl.window_rule({
    match = { workspace = [[name:special:tv-app]] },
    name = [[tv-app-opaque]],
    no_blur = true,
    opacity = [[1 1]],
})

hl.window_rule({
    match = { workspace = 21 },
    name = [[tv-landing-opaque]],
    no_blur = true,
    opacity = [[1 1]],
})
