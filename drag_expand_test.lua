--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: 3-group drag-reorder & expand/collapse test widget
--}}}

script_dir = debug.getinfo(1, "S").source:match("@?(.*/)") or "./"

package.path = package.path
    .. ";" .. script_dir .. "lua/?.lua"
    .. ";" .. script_dir .. "lua/core/?.lua"
    .. ";" .. script_dir .. "lua/draw/?.lua"

JSON_PATH = script_dir:match("^/usr") and ((os.getenv("HOME") or "/tmp") .. "/.conky/tmp/") or (script_dir .. "tmp/")

draw = {}

THEMES = {
    theme = {
        palette = {
            bg_dark = "#202326",
            bg_light = "#31363c",
            fg = "#fcfcfc",
            fg_dim = "#a1a9b1",
            blue = "#3daee9",
            green = "#27ae60",
            orange = "#f67400",
        },
        gradients = {},
        defaults = {
            background = {
                bg = { { 1, "#202326", 0.9 } },
                border = { { 1, "#4a4d52", 1 } },
                border_width = 2,
            },
            bar = {
                fg = { { 1, "#3daee9", 1 } },
                bg = { { 1, "#3a3d41", 1 } },
            },
            text = {
                color = { { 1, "#fcfcfc", 1 } },
            },
        },
    },
}

DEFAULT_THEME = "theme"
_PLASMA_THEME = false
MODULE_PROFILE = { "basic" }
_PADDING = 10
_MOUSE_ENABLED = true

require("require")

-- ═══ GROUP 1: CPU ═══
draw[#draw + 1] = {
    type = "background", group = "g_cpu",
    x = 0, y = 0, w = 320, h = 110, radius = 10,
}
draw[#draw + 1] = {
    type = "text", group = "g_cpu", header = true,
    x = 14, y = 10, w = 260, h = 24,
    text = "CPU — drag card",
    size = 12, weight = "bold", color = { { 1, "#3daee9", 1 } },
    drag = "group",
}
draw[#draw + 1] = {
    type = "text", group = "g_cpu", header = true,
    x = 282, y = 10, w = 28, h = 24,
    text = function() return is_group_expanded("g_cpu") and "[-]" or "[+]" end,
    size = 13, weight = "bold", color = { { 1, "#fcfcfc", 1 } },
    expand = true,
}
draw[#draw + 1] = {
    type = "text", group = "g_cpu",
    x = 14, y = 44, text = "Usage: ${cpu}%   Freq: ${freq_g} GHz",
    size = 11, color = { { 1, "#a1a9b1", 1 } },
}
draw[#draw + 1] = {
    type = "bar", group = "g_cpu",
    x = 14, y = 72, w = 292, h = 12,
    value = "${cpu}", max = 100,
    fg = { { 1, "#3daee9", 1 } },
}

-- ═══ GROUP 2: MEMORY ═══
draw[#draw + 1] = {
    type = "background", group = "g_mem",
    x = 0, y = 0, w = 320, h = 110, radius = 10,
}
draw[#draw + 1] = {
    type = "text", group = "g_mem", header = true,
    x = 14, y = 10, w = 260, h = 24,
    text = "MEMORY — drag card",
    size = 12, weight = "bold", color = { { 1, "#27ae60", 1 } },
    drag = "group",
}
draw[#draw + 1] = {
    type = "text", group = "g_mem", header = true,
    x = 282, y = 10, w = 28, h = 24,
    text = function() return is_group_expanded("g_mem") and "[-]" or "[+]" end,
    size = 13, weight = "bold", color = { { 1, "#fcfcfc", 1 } },
    expand = true,
}
draw[#draw + 1] = {
    type = "text", group = "g_mem",
    x = 14, y = 44, text = "RAM: ${mem} / ${memmax} - ${memperc}%",
    size = 11, color = { { 1, "#a1a9b1", 1 } },
}
draw[#draw + 1] = {
    type = "bar", group = "g_mem",
    x = 14, y = 72, w = 292, h = 12,
    value = "${memperc}", max = 100,
    fg = { { 1, "#27ae60", 1 } },
}

-- ═══ GROUP 3: SYSTEM (starts collapsed) ═══
draw[#draw + 1] = {
    type = "background", group = "g_sys",
    x = 0, y = 0, w = 320, h = 110, radius = 10,
}
draw[#draw + 1] = {
    type = "text", group = "g_sys", header = true,
    x = 14, y = 10, w = 260, h = 24,
    text = "SYSTEM — drag card",
    size = 12, weight = "bold", color = { { 1, "#f67400", 1 } },
    drag = "group",
}
draw[#draw + 1] = {
    type = "text", group = "g_sys", header = true,
    x = 282, y = 10, w = 28, h = 24,
    text = function() return is_group_expanded("g_sys") and "[-]" or "[+]" end,
    size = 13, weight = "bold", color = { { 1, "#fcfcfc", 1 } },
    expand = true,
}
draw[#draw + 1] = {
    type = "text", group = "g_sys",
    x = 14, y = 44, text = "Uptime: ${uptime}",
    size = 11, color = { { 1, "#a1a9b1", 1 } },
}
draw[#draw + 1] = {
    type = "text", group = "g_sys",
    x = 14, y = 70, text = "Load: ${loadavg}",
    size = 11, color = { { 1, "#a1a9b1", 1 } },
}

_GROUPS = {
    { name = "g_cpu", views = { "main" }, draggable = true, collapsed_height = 38 },
    { name = "g_mem", views = { "main" }, draggable = true, collapsed_height = 38 },
    { name = "g_sys", views = { "main" }, draggable = true, collapsed_height = 38, collapsed = true },
}

_VIEWS = {
    { name = "main" },
}

MOUSE_HOVER_IN_GROUP_ACTION = on_hover_group
MOUSE_HOVER_LEAVE_GROUP_ACTION = on_leave_group

init_groups(_GROUPS)
