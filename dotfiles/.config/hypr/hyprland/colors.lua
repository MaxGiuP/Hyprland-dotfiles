hl.config({
    general = {
        col = {
            active_border = { colors = { "rgba(ccc7acee)", "rgba(cdc7a399)" }, angle = 45 },
            inactive_border = "rgba(48474344)",
        },
    },
    group = {
        col = {
            border_active = { colors = { "rgba(ccc7acee)", "rgba(cdc7a399)" }, angle = 45 },
            border_inactive = "rgba(48474344)",
            border_locked_active = "rgba(cdc7a3ee)",
            border_locked_inactive = "rgba(48474344)",
        },
        groupbar = {
            text_color = "rgba(e6e2ddff)",
            text_color_inactive = "rgba(cac6c2aa)",
            col = {
                active = "rgba(ccc7accc)",
                inactive = "rgba(2b2a27cc)",
                locked_active = "rgba(cdc7a3cc)",
                locked_inactive = "rgba(2b2a27aa)",
            },
        },
    },
    misc = {
        background_color = "rgba(141311FF)",
    },
})

hl.window_rule({
    match = { pin = true },
    border_color = "rgba(cdc7a3ee) rgba(ccc7ac88) 45deg",
})
