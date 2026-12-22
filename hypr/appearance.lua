local colors = require("desktop-colors")

hl.config({
    general = {
        layout = "scrolling",
        gaps_in = 5,
        gaps_out = { top = 10, right = 10, bottom = 10, left = 0 },
        border_size = 2,
        col = {
            active_border = colors.active_border,
            inactive_border = colors.inactive_border,
        },
        resize_on_border = true,
    },
    scrolling = {
        column_width = 0.5,
        fullscreen_on_one_column = false,
        focus_fit_method = 1,
        follow_focus = true,
        explicit_column_widths = "0.333, 0.5, 0.667, 1.0",
    },
    decoration = {
        rounding = 12,
        shadow = { enabled = true, range = 12, render_power = 3, color = 0x44000000 },
        blur = { enabled = true, size = 4, passes = 2 },
    },
    input = {
        kb_layout = "us",
        follow_mouse = 1,
        sensitivity = 0,
        touchpad = { natural_scroll = true },
    },
    misc = {
        disable_hyprland_logo = true,
        force_default_wallpaper = -1,
    },
})

hl.curve("easeOutExpo", { type = "bezier", points = { { 0.19, 1 }, { 0.22, 1 } } })
hl.curve("ease", { type = "bezier", points = { { 0.25, 0.1 }, { 0.25, 1 } } })

hl.animation({ leaf = "global", enabled = false })

hl.animation({ leaf = "windowsIn", enabled = true, speed = 1.8, bezier = "easeOutExpo", style = "popin 95%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.2, bezier = "easeOutExpo", style = "popin 97%" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 1.8, bezier = "ease" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.2, bezier = "ease" })

hl.animation({ leaf = "layersIn", enabled = true, speed = 1.6, bezier = "ease", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.2, bezier = "ease", style = "fade" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 1.6, bezier = "ease" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.2, bezier = "ease" })
