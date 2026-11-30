--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[[[
lua/draw/sunburst.lua — Interactive hierarchical Sunburst (Baobab-style) ring chart via Cairo

Ported design & geometry logic from GNOME Baobab (baobab-ringschart.vala / baobab-chart.vala):
- Smooth angle-interpolated color wheel with depth intensity fade & max-channel hover highlight
- Minimum-angle wedge culling (ITEM_MIN_ANGLE) and outer "continued" arc for deeper subtrees
- Center summary label + percentage on hover, drill-down / drill-up navigation (no external app launch)
- Scroll wheel depth zoom (min_depth_limit .. max_depth_limit) with fixed outer bounds
- Optional radial subtips callouts for hovered parent wedges with overlap prevention
]]--

--{{{
-- ## Sunburst
--
-- Generic configurable radial tree visualizer. Works with any hierarchical data
-- source (disk/folder usage, iPhone/iCloud storage, network/CPU breakdowns).
--
-- **Exposed/global functions:**
-- - `draw_sunburst(cr, item)` — Renders a sunburst chart and returns `{x, y, w, h}`.
--}}}

local SUNBURST_DEFAULT = {
    x = 0,
    y = 0,
    inner_radius = 42,
    ring_width = 22,
    ring_gap = 2,
    slice_gap = 1.5,
    max_depth = 4,
    min_depth_limit = 1,
    max_depth_limit = 5,
    start_angle = -90,
    sweep_angle = 360,
    min_angle = 0.03,       -- Baobab ITEM_MIN_ANGLE (~1.7 deg)
    edge_angle = 0.004,     -- Baobab EDGE_ANGLE for continued arcs
    depth_fade = 0.30,      -- Baobab depth darkening factor
    color_mode = "baobab",  -- "baobab" (angle-interpolated) or "palette" (discrete branch)
    palette = {
        "#ef2929", "#f57900", "#edd400",
        "#73d216", "#3465a4", "#75507b",
    },
    border_color = "#1b1e20",
    border_alpha = 0.70,
    border_width = 1.0,
    continued_color = "#9aa6b2",
    continued_alpha = 0.75,
    show_continued = true,
    show_subtips = true,
    center_bg = nil,
    center_bg_alpha = 0.75,
    center_border = nil,
    center_font = "Sans",
    center_size = 13,
    center_color = "#fcfcfc",
    sublabel_size = 10,
    sublabel_color = "#a1a9b1",
    hover_highlight = true,
    scroll_zoom = true,
    reset_on_window_leave = false,
    interactive = true,
}

local SUNBURST_STATE = setmetatable({}, { __mode = "k" })

local function get_state(item)
    local st = SUNBURST_STATE[item]
    if not st then
        st = {
            drill_stack = {},
            wedges = {},
            hovered_idx = nil,
            active_depth = nil,
            cx = 0,
            cy = 0,
            inner_r = 42,
            fixed_max_r = 140,
            start_rad = -math.pi / 2,
            sweep_rad = 2 * math.pi,
        }
        SUNBURST_STATE[item] = st
    end
    return st
end

local function normalize_angle(a, base)
    local two_pi = 2 * math.pi
    while a < base do a = a + two_pi end
    while a >= base + two_pi do a = a - two_pi end
    return a
end

local function hit_wedge(st, ex, ey)
    local dx = ex - st.cx
    local dy = ey - st.cy
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist <= st.inner_r then
        return "center", nil
    end
    local ang = normalize_angle(math.atan(dy, dx), st.start_rad)
    for idx, w in ipairs(st.wedges) do
        if dist >= w.r_in and dist <= w.r_out and ang >= w.a0 and ang <= w.a1 then
            return idx, w.node, w
        end
    end
    return nil, nil, nil
end

local function default_format_value(val, node)
    if node and node.display_value then return tostring(node.display_value) end
    local n = tonumber(val) or 0
    if n == math.floor(n) then return tostring(n) end
    return string.format("%.2f", n)
end

-- Baobab interpolate_colors + get_item_color port
local function get_baobab_color(palette, rel_pos, depth, max_depth, is_hovered, depth_fade)
    local n = #palette
    if n == 0 then return 0.4, 0.6, 0.8, 1.0 end

    local pos = (rel_pos % 1) * n
    local idx_a = math.floor(pos) % n + 1
    local idx_b = (idx_a % n) + 1
    local frac = pos - math.floor(pos)

    local r1, g1, b1 = hex_to_rgba(palette[idx_a], 1.0)
    local r2, g2, b2 = hex_to_rgba(palette[idx_b], 1.0)

    local r = r1 + (r2 - r1) * frac
    local g = g1 + (g2 - g1) * frac
    local b = b1 + (b2 - b1) * frac

    local intensity = 1.0 - (((depth - 1) * (depth_fade or 0.30)) / math.max(1, max_depth))
    intensity = math.max(0.25, math.min(1.0, intensity))
    r = r * intensity
    g = g * intensity
    b = b * intensity

    if is_hovered then
        local max_c = math.max(r, g, b, 0.001)
        r = math.min(1.0, r / max_c)
        g = math.min(1.0, g / max_c)
        b = math.min(1.0, b / max_c)
    end

    return r, g, b, 1.0
end

local _text_ext = cairo_text_extents_t and cairo_text_extents_t:create() or nil

local function draw_centered_text(cr, cx, cy, txt, font, size, hex, alpha, bold)
    if not txt or txt == "" then return end
    local r, g, b, a = hex_to_rgba(hex, alpha or 1.0)
    cairo_select_font_face(
        cr,
        font or "Sans",
        CAIRO_FONT_SLANT_NORMAL,
        bold and CAIRO_FONT_WEIGHT_BOLD or CAIRO_FONT_WEIGHT_NORMAL
    )
    cairo_set_font_size(cr, size or 12)
    local ext = _text_ext or cairo_text_extents_t:create()
    cairo_text_extents(cr, tostring(txt), ext)
    cairo_set_source_rgba(cr, r, g, b, a)
    cairo_move_to(cr, cx - (ext.width * 0.5 + ext.x_bearing), cy - (ext.height * 0.5 + ext.y_bearing))
    cairo_show_text(cr, tostring(txt))
end

local function draw_wedge(cr, cx, cy, r_in, r_out, a0, a1, r, g, b, a, gap_px, border_rgba, border_w, is_hovered, continued, cfg)
    if (a1 - a0) < 0.002 then return end

    local mid_r = (r_in + r_out) * 0.5
    local pad_a = (gap_px or 1.5) / math.max(mid_r, 1)
    local sa = a0 + pad_a * 0.5
    local ea = a1 - pad_a * 0.5
    if ea <= sa then sa, ea = a0, a1 end

    cairo_new_sub_path(cr)
    cairo_arc(cr, cx, cy, r_out, sa, ea)
    cairo_arc_negative(cr, cx, cy, r_in, ea, sa)
    cairo_close_path(cr)

    cairo_set_source_rgba(cr, r, g, b, a)

    if border_rgba or is_hovered then
        cairo_fill_preserve(cr)
        if is_hovered then
            cairo_set_source_rgba(cr, 1, 1, 1, 0.85)
            cairo_set_line_width(cr, (border_w or 1.0) + 0.8)
        else
            cairo_set_source_rgba(cr, border_rgba[1], border_rgba[2], border_rgba[3], border_rgba[4])
            cairo_set_line_width(cr, border_w or 1.0)
        end
        cairo_stroke(cr)
    else
        cairo_fill(cr)
    end

    -- Baobab continued indicator: outer thin arc when subtree continues past max_depth
    if continued and (ea - sa) > (2 * cfg.edge_angle) then
        local cr_r, cr_g, cr_b, cr_a = hex_to_rgba(cfg.continued_color, cfg.continued_alpha)
        cairo_new_sub_path(cr)
        cairo_set_source_rgba(cr, cr_r, cr_g, cr_b, cr_a)
        cairo_set_line_width(cr, 2.5)
        cairo_arc(cr, cx, cy, r_out + 4, sa + cfg.edge_angle, ea - cfg.edge_angle)
        cairo_stroke(cr)
    end
end

local function render_nodes(cr, nodes, cfg, st, depth, max_depth, ring_w, a0, a1, parent_color, border_rgba, parent_idx, rel_path)
    if not nodes or #nodes == 0 or depth > max_depth then return end

    local total = 0
    for _, n in ipairs(nodes) do
        total = total + math.max(0, tonumber(n.value) or 0)
    end
    if total <= 0 then return end

    local r_in = cfg.inner_radius + (depth - 1) * (ring_w + cfg.ring_gap)
    local r_out = r_in + ring_w
    local cur_a = a0
    local sweep = math.max(0.0001, st.sweep_rad)

    for i, node in ipairs(nodes) do
        local val = tonumber(node.value) or 0
        if val > 0 then
            local span = (val / total) * (a1 - a0)
            local next_a = cur_a + span

            if span >= cfg.min_angle then
                local w_idx = #st.wedges + 1
                local is_hovered = cfg.hover_highlight and (st.hovered_idx == w_idx)
                local has_children = node.children and #node.children > 0
                local can_drill = has_children or (node.can_drill == true)
                local continued = cfg.show_continued and can_drill and (depth == max_depth)

                local r, g, b, a
                if node.color then
                    r, g, b, a = hex_to_rgba(node.color, node.alpha or 1.0)
                    if is_hovered then
                        local max_c = math.max(r, g, b, 0.001)
                        r, g, b = math.min(1, r / max_c), math.min(1, g / max_c), math.min(1, b / max_c)
                    end
                elseif cfg.color_mode == "palette" then
                    local hex = parent_color or cfg.palette[((i - 1) % #cfg.palette) + 1]
                    local base_alpha = node.alpha or math.max(0.25, 1.0 - (depth - 1) * 0.12)
                    r, g, b, a = hex_to_rgba(hex, base_alpha)
                    if is_hovered then
                        r, g, b, a = math.min(1, r + 0.14), math.min(1, g + 0.14), math.min(1, b + 0.14), math.min(1, a + 0.15)
                    end
                else
                    local rel_pos = (cur_a - st.start_rad) / sweep
                    r, g, b, a = get_baobab_color(cfg.palette, rel_pos, depth, max_depth, is_hovered, cfg.depth_fade)
                    if node.alpha then a = node.alpha end
                end

                local node_path = {}
                if rel_path then
                    for _, k in ipairs(rel_path) do node_path[#node_path + 1] = k end
                end
                node_path[#node_path + 1] = node.label or node.id or i

                st.wedges[w_idx] = {
                    r_in = r_in,
                    r_out = r_out,
                    a0 = cur_a,
                    a1 = next_a,
                    node = node,
                    parent_idx = parent_idx,
                    rel_path = node_path,
                    pct = (val / total) * 100,
                }

                draw_wedge(cr, st.cx, st.cy, r_in, r_out, cur_a, next_a, r, g, b, a, cfg.slice_gap, border_rgba, cfg.border_width, is_hovered, continued, cfg)

                if has_children then
                    local branch_hex = node.color or parent_color or cfg.palette[((i - 1) % #cfg.palette) + 1]
                    render_nodes(cr, node.children, cfg, st, depth + 1, max_depth, ring_w, cur_a, next_a, branch_hex, border_rgba, w_idx, node_path)
                end
            end

            cur_a = next_a
        end
    end
end

local function rects_overlap(a, b)
    return not (a.x + a.w < b.x or b.x + b.w < a.x or a.y + a.h < b.y or b.y + b.h < a.y)
end

-- Baobab post_draw subtips port: compact radial callouts for hovered parent's children
local function draw_subtips(cr, st, cfg)
    if not cfg.show_subtips or type(st.hovered_idx) ~= "number" then return end

    local children = {}
    for _, w in ipairs(st.wedges) do
        if w.parent_idx == st.hovered_idx and w.node and w.node.label then
            children[#children + 1] = w
        end
    end
    if #children == 0 then return end

    cairo_select_font_face(cr, cfg.center_font or "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL)
    cairo_set_font_size(cr, 9.5)
    local ext = _text_ext or cairo_text_extents_t:create()

    local placed = {}
    local min_x = st.cx - st.fixed_max_r
    local max_x = st.cx + st.fixed_max_r
    local min_y = st.cy - st.fixed_max_r
    local max_y = st.cy + st.fixed_max_r
    local tip_r = st.fixed_max_r - 12

    for _, w in ipairs(children) do
        local label = tostring(w.node.label)
        if #label > 16 then label = label:sub(1, 14) .. ".." end
        cairo_text_extents(cr, label, ext)

        local pad_x, pad_y = 5, 3
        local bw = ext.width + pad_x * 2
        local bh = ext.height + pad_y * 2

        local mid_a = (w.a0 + w.a1) * 0.5
        local mid_r = (w.r_in + w.r_out) * 0.5
        local sx = st.cx + mid_r * math.cos(mid_a)
        local sy = st.cy + mid_r * math.sin(mid_a)

        local tx = st.cx + tip_r * math.cos(mid_a) - bw * 0.5
        local ty = st.cy + tip_r * math.sin(mid_a) - bh * 0.5
        tx = math.max(min_x, math.min(max_x - bw, tx))
        ty = math.max(min_y, math.min(max_y - bh, ty))

        local box = { x = math.floor(tx), y = math.floor(ty), w = math.ceil(bw), h = math.ceil(bh) }
        local overlaps = false
        for _, prev in ipairs(placed) do
            if rects_overlap(box, prev) then
                overlaps = true
                break
            end
        end

        if not overlaps then
            placed[#placed + 1] = box

            -- Leader line + center dot
            cairo_set_source_rgba(cr, 0.9, 0.94, 0.98, 0.75)
            cairo_set_line_width(cr, 1.0)
            cairo_move_to(cr, sx, sy)
            cairo_line_to(cr, box.x + box.w * 0.5, box.y + box.h * 0.5)
            cairo_stroke(cr)

            cairo_new_sub_path(cr)
            cairo_arc(cr, sx, sy, 1.8, 0, 2 * math.pi)
            cairo_fill(cr)

            -- Pill background + border + text
            cairo_set_source_rgba(cr, 0.08, 0.11, 0.16, 0.90)
            cairo_rectangle(cr, box.x, box.y, box.w, box.h)
            cairo_fill_preserve(cr)
            cairo_set_source_rgba(cr, 0.36, 0.78, 1.0, 0.75)
            cairo_set_line_width(cr, 1.0)
            cairo_stroke(cr)

            cairo_set_source_rgba(cr, 0.96, 0.97, 0.99, 1.0)
            cairo_move_to(cr, box.x + pad_x - ext.x_bearing, box.y + pad_y - ext.y_bearing)
            cairo_show_text(cr, label)
        end
    end
end

local function ensure_mouse_hooks(item, cfg)
    local st = get_state(item)
    if st.hooks_attached then return end
    st.hooks_attached = true

    local function update_hover(ev)
        if not ev then return end
        local idx = hit_wedge(st, ev.x, ev.y)
        st.hovered_idx = (type(idx) == "number") and idx or nil
        if type(idx) == "number" and st.wedges[idx] and type(item.on_hover) == "function" then
            item.on_hover(st.wedges[idx].node, item)
        end
    end

    if not item.hover then item.hover = update_hover end
    if not item.hover_move then item.hover_move = update_hover end

    if not item.reset_drill then
        item.reset_drill = function()
            st.drill_stack = {}
            st.hovered_idx = nil
        end
    end

    if not item.leave then
        item.leave = function(ev)
            st.hovered_idx = nil
            if cfg.reset_on_window_leave and ev and ev.type == "mouse_leave" and #st.drill_stack > 0 then
                st.drill_stack = {}
            end
        end
    end

    if not item.click then
        item.click = function(ev)
            if not ev then return end
            local idx, node, wedge = hit_wedge(st, ev.x, ev.y)
            if idx == "center" then
                if #st.drill_stack > 0 then
                    table.remove(st.drill_stack)
                    st.hovered_idx = nil
                end
                return
            end
            if not node then return end
            if type(node.click) == "function" then
                node.click(node, item)
                return
            end
            if type(item.on_click) == "function" then
                item.on_click(node, item)
                return
            end
            local has_children = node.children and #node.children > 0
            if has_children or (node.can_drill == true and type(item.on_drill) == "function") then
                if wedge and wedge.rel_path and #wedge.rel_path > 0 then
                    for _, k in ipairs(wedge.rel_path) do
                        st.drill_stack[#st.drill_stack + 1] = k
                    end
                else
                    st.drill_stack[#st.drill_stack + 1] = node.label or node.id or #st.drill_stack + 1
                end
                st.hovered_idx = nil
                if not has_children and type(item.on_drill) == "function" then
                    item.on_drill(node, st.drill_stack, item)
                end
            end
        end
    end

    if not item.rclick then
        item.rclick = function()
            if #st.drill_stack > 0 then
                table.remove(st.drill_stack)
                st.hovered_idx = nil
            end
        end
    end

    if not item.mclick then
        item.mclick = function()
            if #st.drill_stack > 0 then
                st.drill_stack = {}
                st.hovered_idx = nil
            end
        end
    end

    if cfg.scroll_zoom then
        if not item.scroll_up then
            item.scroll_up = function()
                local cur = st.active_depth or cfg.max_depth
                if cur < cfg.max_depth_limit then
                    st.active_depth = cur + 1
                    st.hovered_idx = nil
                end
            end
        end
        if not item.scroll_down then
            item.scroll_down = function()
                local cur = st.active_depth or cfg.max_depth
                if cur > cfg.min_depth_limit then
                    st.active_depth = cur - 1
                    st.hovered_idx = nil
                end
            end
        end
    end
end

local function resolve_drill_root(tree, drill_stack)
    local cur = tree
    for _, key in ipairs(drill_stack) do
        local found = nil
        if cur and cur.children then
            for _, child in ipairs(cur.children) do
                if (child.label or child.id) == key then
                    found = child
                    break
                end
            end
        end
        if not found then
            return cur, true
        end
        cur = found
    end
    return cur, false
end

function draw_sunburst(cr, item)
    if not conky_window then return end

    local cfg = {}
    for k, v in pairs(SUNBURST_DEFAULT) do cfg[k] = v end
    for k, v in pairs(item) do cfg[k] = v end

    local st = get_state(item)
    if not st.active_depth then
        st.active_depth = cfg.max_depth
    end
    local active_depth = math.max(cfg.min_depth_limit, math.min(cfg.max_depth_limit, st.active_depth))
    st.active_depth = active_depth

    local fixed_max_r = cfg.inner_radius + cfg.max_depth * (cfg.ring_width + cfg.ring_gap)
    local ring_w = math.max(6, (fixed_max_r - cfg.inner_radius) / active_depth - cfg.ring_gap)
    local diam = fixed_max_r * 2
    if not item.w and not item.width then item.w = diam end
    if not item.h and not item.height then item.h = diam end

    st.cx = (tonumber(cfg.x) or 0) + fixed_max_r
    st.cy = (tonumber(cfg.y) or 0) + fixed_max_r
    st.inner_r = cfg.inner_radius
    st.fixed_max_r = fixed_max_r
    st.start_rad = math.rad(cfg.start_angle)
    st.sweep_rad = math.rad(cfg.sweep_angle)
    st.wedges = {}

    if cfg.interactive then
        ensure_mouse_hooks(item, cfg)
    end

    local tree = type(cfg.data) == "function" and cfg.data() or cfg.data
    if type(tree) ~= "table" or not tree.children then
        return { x = st.cx - fixed_max_r, y = st.cy - fixed_max_r, w = diam, h = diam }
    end

    local active_root, stale = resolve_drill_root(tree, st.drill_stack)
    if stale then st.drill_stack = {} end

    local border_rgba = cfg.border_color and { hex_to_rgba(cfg.border_color, cfg.border_alpha) } or nil

    if cfg.center_bg then
        local br, bg, bb, ba = hex_to_rgba(cfg.center_bg, cfg.center_bg_alpha)
        cairo_new_sub_path(cr)
        cairo_arc(cr, st.cx, st.cy, math.max(1, cfg.inner_radius - cfg.ring_gap), 0, 2 * math.pi)
        cairo_set_source_rgba(cr, br, bg, bb, ba)
        if cfg.center_border then
            cairo_fill_preserve(cr)
            local cr_r, cr_g, cr_b, cr_a = hex_to_rgba(cfg.center_border, 0.7)
            cairo_set_source_rgba(cr, cr_r, cr_g, cr_b, cr_a)
            cairo_set_line_width(cr, 1.0)
            cairo_stroke(cr)
        else
            cairo_fill(cr)
        end
    end

    render_nodes(cr, active_root.children, cfg, st, 1, active_depth, ring_w, st.start_rad, st.start_rad + st.sweep_rad, nil, border_rgba, nil)
    draw_subtips(cr, st, cfg)

    local fmt = type(cfg.format_value) == "function" and cfg.format_value or default_format_value
    local hovered_w = (type(st.hovered_idx) == "number") and st.wedges[st.hovered_idx] or nil
    local hovered_node = hovered_w and hovered_w.node or nil

    local main_lbl, sub_lbl
    if hovered_node then
        main_lbl = hovered_node.label or ""
        local val_str = hovered_node.sublabel or fmt(hovered_node.value, hovered_node)
        sub_lbl = string.format("%s · %.1f%%", val_str, hovered_w.pct or 0)
    elseif #st.drill_stack > 0 and active_root then
        main_lbl = active_root.label or ""
        sub_lbl = active_root.sublabel or fmt(active_root.value, active_root)
    else
        main_lbl = type(cfg.center_label) == "function" and cfg.center_label(tree) or (tree.center_label or cfg.center_label or tree.label or "")
        sub_lbl = type(cfg.center_sublabel) == "function" and cfg.center_sublabel(tree) or (tree.center_sublabel or cfg.center_sublabel or "")
    end

    if main_lbl ~= "" and sub_lbl ~= "" then
        draw_centered_text(cr, st.cx, st.cy - cfg.sublabel_size * 0.65, main_lbl, cfg.center_font, cfg.center_size, cfg.center_color, 1.0, true)
        draw_centered_text(cr, st.cx, st.cy + cfg.center_size * 0.7, sub_lbl, cfg.center_font, cfg.sublabel_size, cfg.sublabel_color, 0.95, false)
    elseif main_lbl ~= "" then
        draw_centered_text(cr, st.cx, st.cy, main_lbl, cfg.center_font, cfg.center_size, cfg.center_color, 1.0, true)
    end

    return { x = st.cx - fixed_max_r, y = st.cy - fixed_max_r, w = diam, h = diam }
end
