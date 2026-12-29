hl.config({
    general = {
        col = {
            active_border = { colors = { "rgba(ffb1c1ee)", "rgba(ecbe9199)" }, angle = 45 },
            inactive_border = "rgba(52434544)",
        },
    },
    group = {
        col = {
            border_active = { colors = { "rgba(ffb1c1ee)", "rgba(ecbe9199)" }, angle = 45 },
            border_inactive = "rgba(52434544)",
            border_locked_active = "rgba(ecbe91ee)",
            border_locked_inactive = "rgba(52434544)",
        },
        groupbar = {
            text_color = "rgba(efdee0ff)",
            text_color_inactive = "rgba(d6c2c4aa)",
            col = {
                active = "rgba(ffb1c1cc)",
                inactive = "rgba(312829cc)",
                locked_active = "rgba(ecbe91cc)",
                locked_inactive = "rgba(312829aa)",
            },
        },
    },
    misc = {
        background_color = "rgba(191113FF)",
    },
})

hl.window_rule({
    match = { pin = true },
    border_color = "rgba(ecbe91ee) rgba(ffb1c188) 45deg",
})
