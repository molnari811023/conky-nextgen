-- debug/treemap_home_test.lua — Interactive Baobab-style $HOME Treemap widget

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
        return home_cache.data or { center_label = "Scanning...", children = {} }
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

function conky_treemap_home_update()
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
    x = 0, y = 0, w = 820, h = 440,
    radius = 14,
}

draw[#draw + 1] = {
    type = "text",
    x = 20, y = 26,
    text = "HOME DISK USAGE · TREEMAP",
    size = 15, weight = "bold",
    color = { { 1, "#5cc8ff", 1 } },
}

draw[#draw + 1] = {
    type = "text",
    x = 800, y = 26,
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
    x1 = 18, y1 = 42, x2 = 802, y2 = 42,
    thickness = 1,
    color = { { 1, "#5cc8ff", 0.35 } },
}

local treemap_item = {
    type = "treemap",
    x = 304, y = 52,
    w = 498, h = 344,
    padding = 6,
    max_depth = 5,
    reset_on_window_leave = true,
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

local function get_active_children()
    local root = treemap_item.active_root or load_home_tree()
    local ch = root and root.children or {}
    local total = 0
    for _, n in ipairs(ch) do total = total + (tonumber(n.value) or 0) end
    return root, ch, total
end

-- Left Baobab-style folder list
draw[#draw + 1] = {
    type = "text",
    x = 20, y = 62,
    w = 200, h = 18,
    size = 11, weight = "bold",
    color = { { 1, "#f5bd5c", 1 } },
    text = function()
        local stack = treemap_item.drill_stack
        if stack and #stack > 0 then
            local p = "~/" .. table.concat(stack, "/")
            if #p > 28 then p = "..." .. p:sub(#p - 24) end
            return p
        end
        return "~/"
    end,
    click = function()
        if treemap_item.reset_drill then treemap_item.reset_drill() end
    end,
}

draw[#draw + 1] = {
    type = "text",
    x = 286, y = 62,
    w = 60, h = 18,
    align = "right",
    size = 10, weight = "bold",
    color = { { 1, "#5cc8ff", 1 } },
    text = function()
        local stack = treemap_item.drill_stack
        return (stack and #stack > 0) and "← Vissza" or ""
    end,
    click = function()
        if treemap_item.drill_up then treemap_item.drill_up() end
    end,
}

local LIST_COLORS = { "#ef2929", "#f57900", "#edd400", "#73d216", "#3465a4", "#75507b" }
for row = 1, 10 do
    local ry = 84 + (row - 1) * 31
    draw[#draw + 1] = {
        type = "text",
        x = 20, y = ry,
        w = 175, h = 22,
        size = 10.5,
        color = { { 1, "#e6edf3", 1 } },
        text = function()
            local _, ch = get_active_children()
            local node = ch[row]
            if not node then return "" end
            local lbl = tostring(node.label or "")
            if #lbl > 21 then lbl = lbl:sub(1, 19) .. ".." end
            local prefix = (node.children and #node.children > 0 or node.can_drill) and "▸ " or "  "
            return prefix .. lbl
        end,
        click = function()
            local _, ch = get_active_children()
            local node = ch[row]
            if node and treemap_item.drill_into then
                treemap_item.drill_into(node)
            end
        end,
    }
    draw[#draw + 1] = {
        type = "text",
        x = 286, y = ry,
        align = "right",
        size = 10,
        color = { { 1, "#9aa6b2", 1 } },
        text = function()
            local _, ch, total = get_active_children()
            local node = ch[row]
            if not node then return "" end
            local pct = total > 0 and ((tonumber(node.value) or 0) / total * 100) or 0
            return string.format("%s  %.0f%%", node.display_value or "", pct)
        end,
    }
    draw[#draw + 1] = {
        type = "bar",
        x = 20, y = ry + 8,
        w = 266, h = 4,
        radius = 2,
        bg = { { 1, "#1e293b", 0.8 } },
        fg = { { 1, LIST_COLORS[((row - 1) % #LIST_COLORS) + 1], 0.9 } },
        draw_me = function()
            local _, ch = get_active_children()
            return ch[row] ~= nil
        end,
        value = function()
            local _, ch, total = get_active_children()
            local node = ch[row]
            if not node or total <= 0 then return 0 end
            return (tonumber(node.value) or 0) / total * 100
        end,
    }
end

draw[#draw + 1] = {
    type = "line",
    x1 = 295, y1 = 52, x2 = 295, y2 = 396,
    thickness = 1,
    color = { { 1, "#5cc8ff", 0.25 } },
}

draw[#draw + 1] = treemap_item

draw[#draw + 1] = {
    type = "text",
    x = 410, y = 418,
    align = "center",
    size = 10,
    color = { { 1, "#9aa6b2", 1 } },
    text = "Hover: részletek  |  Kattintás: belépés  |  Jobb klikk: vissza  |  Görgő: mélység",
}

MOUSE_LEAVE_ACTION = function()
    if treemap_item.reset_drill then
        treemap_item.reset_drill()
    end
end

init_groups(_GROUPS)
