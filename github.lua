-- debug/github_traffic_test.lua — GitHub 14-day Clones BarChart (#25 autoscale)

local src = (debug.getinfo(1, "S").source or ""):gsub("^@", "")
local here = src:match("^(.*[/\\])[^/\\]*$") or "./"
script_dir = here:gsub("[/\\]debug[/\\]?$", "/")
if script_dir == "" then script_dir = "./" end

package.path = package.path
    .. ";" .. script_dir .. "lua/?.lua"
    .. ";" .. script_dir .. "lua/core/?.lua"
    .. ";" .. script_dir .. "lua/draw/?.lua"

JSON_PATH = script_dir .. "tmp/"
ICON_BASE = script_dir .. "icons/"
ICON_THEME = "default"
MOON_ICON_BASE = script_dir .. "icons/moon/"
WIND_ICON_BASE = script_dir .. "icons/wind/"

draw = {}

THEMES = {
    theme = {
        palette = {
            bg = "#151d2b",
            fg = "#f4f7fb",
            dim = "#9aa6b2",
            accent = "#5cc8ff",
        },
        defaults = {
            background = {
                bg = { { 1, "#151d2b", 0.94 } },
                border = { { 0.00, "#5cc8ff", 0.9 }, { 0.50, "#ece5ff", 0.9 }, { 1.00, "#5cc8ff", 0.9 } },
                border_width = 2,
            },
            text = {
                color = { { 1, "#f4f7fb", 1 } },
            },
        },
    },
}

DEFAULT_THEME = "theme"
MODULE_PROFILE = { "github" }
_PADDING = 10
_GROUPS = {}
_VIEWS = { { name = "main" } }
_MOUSE_ENABLED = true

require("require")

local active_repo_idx = 1
local last_fetch = 0

function conky_github_traffic_update()
    local now = os.time()
    if now - last_fetch >= 900 then
        last_fetch = now
        local attr = lfs and lfs.attributes(JSON_PATH .. "github.json")
        if attr and attr.modification and (now - attr.modification) < 900 then
            return ""
        end
        local script = script_dir .. "sh/github.sh"
        if lfs and lfs.attributes(script, "mode") == "file" then
            os.execute("/usr/bin/bash '" .. script .. "' >/dev/null 2>&1 &")
        end
    end
    return ""
end

draw[#draw + 1] = {
    type = "background",
    x = 0, y = 0, w = 520, h = 290,
    radius = 14,
}

draw[#draw + 1] = {
    type = "text",
    x = 20, y = 26,
    w = 290, h = 20,
    size = 15, weight = "bold",
    color = { { 1, "#5cc8ff", 1 } },
    text = function()
        return conky_github_repo_slug(active_repo_idx)
    end,
    click = function()
        local total = tonumber(conky_github_repo_count()) or 1
        if total > 1 then
            active_repo_idx = (active_repo_idx % total) + 1
        end
    end,
}

draw[#draw + 1] = {
    type = "text",
    x = 500, y = 26,
    align = "right",
    font = "MesloLGS Nerd Font",
    size = 12, weight = "bold",
    color = { { 1, "#f5bd5c", 1 } },
    text = function()
        return string.format(
            "\u{f005} %s   \u{e725} %s   Clones: %s · %s uniq",
            conky_github_stars(active_repo_idx),
            conky_github_forks(active_repo_idx),
            conky_github_clones_total(active_repo_idx),
            conky_github_clones_uniques(active_repo_idx)
        )
    end,
}

draw[#draw + 1] = {
    type = "line",
    x1 = 18, y1 = 42, x2 = 502, y2 = 42,
    thickness = 1,
    color = { { 1, "#5cc8ff", 0.35 } },
}

draw[#draw + 1] = {
    type = "barchart",
    x = 20, y = 56,
    w = 480, h = 190,
    autoscale = true,
    cluster_gap = 6,
    bar_radius = 4,
    value_pos = "inside_bottom",
    value_size = 9.5,
    label_size = 9,
    label_step = 2,
    palette = { "#3daee9" },
    data = function()
        return github_clones_bars(active_repo_idx)
    end,
}

draw[#draw + 1] = {
    type = "text",
    x = 260, y = 268,
    align = "center",
    size = 10,
    color = { { 1, "#9aa6b2", 1 } },
    text = function()
        return string.format(
            "14-day GitHub Clones · Views: %s · %s uniq",
            conky_github_views_total(active_repo_idx),
            conky_github_views_uniques(active_repo_idx)
        )
    end,
}

init_groups(_GROUPS)
