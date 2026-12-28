hl.config({
    general = {
        col = {
            active_border = { colors = { "rgba(bec7d5ee)", "rgba(bac8db99)" }, angle = 45 },
            inactive_border = "rgba(47474844)",
        },
    },
    group = {
        col = {
            border_active = { colors = { "rgba(bec7d5ee)", "rgba(bac8db99)" }, angle = 45 },
            border_inactive = "rgba(47474844)",
            border_locked_active = "rgba(bac8dbee)",
            border_locked_inactive = "rgba(47474844)",
        },
        groupbar = {
            text_color = "rgba(e4e2e3ff)",
            text_color_inactive = "rgba(c8c6c7aa)",
            col = {
                active = "rgba(bec7d5cc)",
                inactive = "rgba(2a2a2bcc)",
                locked_active = "rgba(bac8dbcc)",
                locked_inactive = "rgba(2a2a2baa)",
            },
        },
    },
    misc = {
        background_color = "rgba(131314FF)",
    },
})

hl.window_rule({
    match = { pin = true },
    border_color = "rgba(bac8dbee) rgba(bec7d588) 45deg",
})
