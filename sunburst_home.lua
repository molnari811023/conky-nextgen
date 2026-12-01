-- debug/sunburst_home_test.lua — Large interactive Baobab-style $HOME Sunburst widget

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
_PADDING = 10
_GROUPS = {}
_VIEWS = { { name = "main" } }
_MOUSE_ENABLED = true

require("require")

local home_cache = { mtime = -1, last_check = 0, data = nil }
local sub_cache = {}
local pending_drill = nil
local last_fetch_trigger = 0

local function read_json_file(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local raw = f:read("*a")
    f:close()
    if not raw or raw == "" or not json then return nil end
    local ok, decoded = pcall(json.decode, raw)
    if ok and type(decoded) == "table" then return decoded end
    return nil
end

local function apply_sub_cache(node)
    if type(node) ~= "table" then return end
    if node.path and sub_cache[node.path] and (not node.children or #node.children == 0) then
        node.children = sub_cache[node.path]
    end
    if node.children then
        for _, ch in ipairs(node.children) do
            apply_sub_cache(ch)
        end
    end
end

local function check_pending_drill()
    if not pending_drill then return end
    local sub_path = JSON_PATH .. "home_sub_tree.json"
    local attr = lfs and lfs.attributes(sub_path)
    if not attr or attr.mode ~= "file" then return end
    local decoded = read_json_file(sub_path)
    if decoded and decoded.path == pending_drill.path then
        local ch = decoded.children or {}
        sub_cache[pending_drill.path] = ch
        pending_drill.node.children = ch
        pending_drill.node.can_drill = (#ch > 0)
        pending_drill = nil
    end
end

local function load_home_tree()
    check_pending_drill()

    local now = os.time()
    if home_cache.data and (now - home_cache.last_check) < 2 then
        return home_cache.data
    end
    home_cache.last_check = now
    local path = JSON_PATH .. "home_tree.json"
    local attr = lfs and lfs.attributes(path)
    if not attr or attr.mode ~= "file" then
        return home_cache.data or { center_label = "Scanning...", center_sublabel = os.getenv("HOME") or "~", children = {} }
    end
    if attr.modification ~= home_cache.mtime then
        local decoded = read_json_file(path)
        if decoded then
            apply_sub_cache(decoded)
            home_cache.mtime = attr.modification
            home_cache.data = decoded
        end
    end
    return home_cache.data or { center_label = "Scanning...", children = {} }
end

function conky_sunburst_home_update()
    local now = os.time()
    if now - last_fetch_trigger >= 120 then
        last_fetch_trigger = now
        local attr = lfs and lfs.attributes(JSON_PATH .. "home_tree.json")
        if attr and attr.modification and (now - attr.modification) < 120 then
            return ""
        end
        local script = script_dir .. "sh/fetch_home_tree.sh"
        if lfs and lfs.attributes(script, "mode") == "file" then
            os.execute("/usr/bin/bash '" .. script .. "' >/dev/null 2>&1 &")
        end
    end
    return ""
end

draw[#draw + 1] = {
    type = "background",
    x = 0, y = 0, w = 460, h = 500,
    radius = 14,
}

draw[#draw + 1] = {
    type = "text",
    x = 20, y = 26,
    text = "HOME DISK USAGE · BAOBAB",
    size = 15, weight = "bold",
    color = { { 1, "#5cc8ff", 1 } },
}

draw[#draw + 1] = {
    type = "text",
    x = 440, y = 26,
    align = "right",
    size = 14, weight = "bold",
    color = { { 1, "#f5bd5c", 1 } },
    text = function()
        local t = load_home_tree()
        return t.center_label or "..."
    end,
}

draw[#draw + 1] = {
    type = "line",
    x1 = 18, y1 = 42, x2 = 442, y2 = 42,
    thickness = 1,
    color = { { 1, "#5cc8ff", 0.35 } },
}

local sunburst_item = {
    type = "sunburst",
    x = 39, y = 56,
    inner_radius = 62,
    ring_width = 40,
    ring_gap = 3,
    slice_gap = 2.0,
    max_depth = 3,
    reset_on_window_leave = true,
    center_bg = "#0f1520",
    center_border = "#5cc8ff",
    center_size = 15,
    sublabel_size = 11,
    data = function()
        return load_home_tree()
    end,
    on_drill = function(node)
        if not node or not node.path or node.path == "" then return end
        if sub_cache[node.path] then
            node.children = sub_cache[node.path]
            return
        end
        pending_drill = { path = node.path, node = node }
        local script = script_dir .. "sh/fetch_home_tree.sh"
        local out_file = JSON_PATH .. "home_sub_tree.json"
        if lfs and lfs.attributes(script, "mode") == "file" then
            local cmd = string.format(
                "/usr/bin/bash '%s' '%s' 3 '%s' >/dev/null 2>&1 &",
                script:gsub("'", "'\\''"),
                tostring(node.path):gsub("'", "'\\''"),
                out_file:gsub("'", "'\\''")
            )
            os.execute(cmd)
        end
    end,
}
draw[#draw + 1] = sunburst_item

draw[#draw + 1] = {
    type = "text",
    x = 230, y = 472,
    align = "center",
    size = 10,
    color = { { 1, "#9aa6b2", 1 } },
    text = "Hover: részletek  |  Kattintás: belépés  |  Közép/Jobb klikk: vissza  |  Görgő: mélység",
}

MOUSE_LEAVE_ACTION = function()
    if sunburst_item.reset_drill then
        sunburst_item.reset_drill()
    end
end

init_groups(_GROUPS)
