--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[[[
lua/draw/barchart.lua — Configurable, resizable Vertical & Clustered Bar Chart via Cairo

Inspired by DataVizProject #25 (clustered/simple vertical bars with values):
- Fully resizable (`x`, `y`, `w`, `h`) with automatic bar width & spacing calculation
- `autoscale = true`: largest value automatically scales to 100% chart height (or fixed `max_value`)
- Supports both single-value bars (`{ label, value }`) and multi-bar clusters (`{ label, values = { v1, v2 } }`)
- Value labels (`inside_bottom`, `top`, `below`, `none`) + category labels below
- Optional background gridlines, rounded top corners, custom palette, and hover highlight + tooltip
]]--

--{{{
-- ## BarChart
--
-- Generic configurable vertical & clustered bar chart visualizer. Works with any
-- numeric series (GitHub 14-day traffic, CPU cores, vnstat daily bandwidth, disk usage).
--
-- **Exposed/global functions:**
-- - `draw_barchart(cr, item)` — Renders a bar chart and returns `{x, y, w, h}`.
--}}}

local BARCHART_DEFAULT = {
    x = 0,
    y = 0,
    w = 380,
    h = 160,
    autoscale = true,
    min_value = 0,
    max_value = 100,
    cluster_gap = 6,
    bar_gap = 2,
    bar_radius = 3,
    palette = { "#3daee9", "#f67400", "#27ae60", "#da4453", "#9b59b6" },
    bar_color = nil,
    bar_alpha = 0.92,
    zero_height = 2,
    show_grid = true,
    grid_steps = 4,
    grid_color = "#9aa6b2",
    grid_alpha = 0.16,
    baseline_color = "#9aa6b2",
    baseline_alpha = 0.40,
    show_values = true,
    value_pos = "inside_bottom", -- "inside_bottom", "top", "below", "none"
    value_size = 9.5,
    value_color = "#fcfcfc",
    show_labels = true,
    label_size = 9,
    label_color = "#a1a9b1",
    label_step = 0,              -- 0 = auto-fit labels without overlap
    font = "Sans",
    show_tooltip = true,
    hover_highlight = true,
    interactive = true,
}

local BARCHART_STATE = setmetatable({}, { __mode = "k" })

local function get_state(item)
    local st = BARCHART_STATE[item]
    if not st then
        st = {
            bars = {},
            hovered_idx = nil,
            bx = 0,
            by = 0,
            bw = 380,
            bh = 160,
        }
        BARCHART_STATE[item] = st
    end
    return st
end

local _text_ext = cairo_text_extents_t and cairo_text_extents_t:create() or nil

local function format_num(v)
    local n = tonumber(v) or 0
    if n == math.floor(n) then return tostring(math.floor(n)) end
    return string.format("%.1f", n)
end

local function draw_bar_rect(cr, x, y, w, h, radius)
    local r = math.min(radius or 0, w * 0.5, h * 0.5)
    if r <= 0.5 or h < 4 then
        cairo_rectangle(cr, x, y, w, h)
        return
    end
    -- Rounded top corners, flat bottom (classic bar chart)
    cairo_new_sub_path(cr)
    cairo_move_to(cr, x, y + h)
    cairo_line_to(cr, x, y + r)
    cairo_arc(cr, x + r, y + r, r, math.pi, 1.5 * math.pi)
    cairo_line_to(cr, x + w - r, y)
    cairo_arc(cr, x + w - r, y + r, r, 1.5 * math.pi, 2 * math.pi)
    cairo_line_to(cr, x + w, y + h)
    cairo_close_path(cr)
end

local function draw_text_centered(cr, cx, cy, txt, font, size, hex, alpha, bold)
    if not txt or txt == "" then return end
    local r, g, b, a = hex_to_rgba(hex, alpha or 1.0)
    cairo_select_font_face(
        cr,
        font or "Sans",
        CAIRO_FONT_SLANT_NORMAL,
        bold and CAIRO_FONT_WEIGHT_BOLD or CAIRO_FONT_WEIGHT_NORMAL
    )
    cairo_set_font_size(cr, size or 9.5)
    local ext = _text_ext or cairo_text_extents_t:create()
    cairo_text_extents(cr, tostring(txt), ext)
    cairo_set_source_rgba(cr, r, g, b, a)
    cairo_move_to(cr, cx - (ext.width * 0.5 + ext.x_bearing), cy - (ext.height * 0.5 + ext.y_bearing))
    cairo_show_text(cr, tostring(txt))
    return ext.width, ext.height
end

local function hit_bar(st, ex, ey)
    for idx, b in ipairs(st.bars) do
        if ex >= b.x and ex <= b.x + b.w and ey >= b.hit_y and ey <= b.hit_y + b.hit_h then
            return idx, b
        end
    end
    return nil, nil
end

local function ensure_mouse_hooks(item)
    local st = get_state(item)
    if st.hooks_attached then return end
    st.hooks_attached = true

    local function update_hover(ev)
        if not ev then return end
        local idx, bar = hit_bar(st, ev.x, ev.y)
        st.hovered_idx = idx
        item.hovered_info = bar
        if idx and type(item.on_hover) == "function" then
            item.on_hover(bar, item)
        end
    end

    if not item.hover then item.hover = update_hover end
    if not item.hover_move then item.hover_move = update_hover end
    if not item.leave then
        item.leave = function()
            st.hovered_idx = nil
            item.hovered_info = nil
        end
    end
    if not item.click then
        item.click = function(ev)
            if not ev then return end
            local idx, bar = hit_bar(st, ev.x, ev.y)
            if idx and type(item.on_click) == "function" then
                item.on_click(bar, item)
            end
        end
    end
end

local function draw_tooltip(cr, st, cfg)
    if not cfg.show_tooltip or type(st.hovered_idx) ~= "number" then return end
    local b = st.bars[st.hovered_idx]
    if not b then return end

    local lbl = (b.label and b.label ~= "") and (b.label .. "  ·  ") or ""
    local text = string.format("%s%s", lbl, format_num(b.value))

    cairo_select_font_face(cr, cfg.font, CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
    cairo_set_font_size(cr, 10)
    local ext = _text_ext or cairo_text_extents_t:create()
    cairo_text_extents(cr, text, ext)

    local pad_x, pad_y = 7, 4
    local bw = ext.width + pad_x * 2
    local bh = ext.height + pad_y * 2
    local tx = math.max(st.bx + 2, math.min(st.bx + st.bw - bw - 2, b.x + b.w * 0.5 - bw * 0.5))
    local ty = math.max(st.by + 2, b.y - bh - 6)

    cairo_set_source_rgba(cr, 0.06, 0.09, 0.14, 0.94)
    cairo_rectangle(cr, math.floor(tx), math.floor(ty), math.ceil(bw), math.ceil(bh))
    cairo_fill_preserve(cr)
    cairo_set_source_rgba(cr, 0.36, 0.78, 1.0, 0.85)
    cairo_set_line_width(cr, 1.0)
    cairo_stroke(cr)

    cairo_set_source_rgba(cr, 0.96, 0.98, 1.0, 1.0)
    cairo_move_to(cr, math.floor(tx) + pad_x - ext.x_bearing, math.floor(ty) + pad_y - ext.y_bearing)
    cairo_show_text(cr, text)
end

function draw_barchart(cr, item)
    if not conky_window then return end

    local cfg = {}
    for k, v in pairs(BARCHART_DEFAULT) do cfg[k] = v end
    for k, v in pairs(item) do cfg[k] = v end

    local bx = tonumber(cfg.x) or 0
    local by = tonumber(cfg.y) or 0
    local bw = math.max(40, tonumber(cfg.w or cfg.width) or BARCHART_DEFAULT.w)
    local bh = math.max(40, tonumber(cfg.h or cfg.height) or BARCHART_DEFAULT.h)

    if not item.w and not item.width then item.w = bw end
    if not item.h and not item.height then item.h = bh end

    local st = get_state(item)
    st.bx, st.by, st.bw, st.bh = bx, by, bw, bh
    st.bars = {}

    if cfg.interactive then
        ensure_mouse_hooks(item)
    end

    local raw = type(cfg.data) == "function" and cfg.data() or cfg.data
    if type(raw) ~= "table" or #raw == 0 then
        return { x = bx, y = by, w = bw, h = bh }
    end

    -- Normalize entries into clusters: { label, values = {...}, colors = {...} }
    local clusters = {}
    local max_val = tonumber(cfg.min_value) or 0
    local max_series = 1
    for i, entry in ipairs(raw) do
        if type(entry) == "number" then
            clusters[i] = { label = tostring(i), values = { entry } }
            if entry > max_val then max_val = entry end
        elseif type(entry) == "table" then
            local vals = entry.values
            if type(vals) ~= "table" then
                vals = { tonumber(entry.value) or 0 }
            end
            if #vals > max_series then max_series = #vals end
            for _, v in ipairs(vals) do
                local nv = tonumber(v) or 0
                if nv > max_val then max_val = nv end
            end
            clusters[i] = {
                label = entry.label or tostring(i),
                values = vals,
                color = entry.color,
            }
        end
    end

    local scale_max = cfg.autoscale and max_val or (tonumber(cfg.max_value) or 100)
    if scale_max <= 0 then scale_max = 1 end

    -- Reserve vertical margins for top/below value labels and bottom category labels
    local top_pad = (cfg.show_values and cfg.value_pos == "top") and (cfg.value_size + 6) or 4
    local bot_pad = 4
    if cfg.show_values and cfg.value_pos == "below" then
        bot_pad = bot_pad + cfg.value_size + 4
    end
    if cfg.show_labels then
        bot_pad = bot_pad + cfg.label_size + 6
    end

    local plot_x = bx
    local plot_y = by + top_pad
    local plot_w = bw
    local plot_h = math.max(16, bh - top_pad - bot_pad)
    local base_y = plot_y + plot_h

    -- Optional horizontal gridlines
    if cfg.show_grid and cfg.grid_steps > 0 then
        local gr, gg, gb, ga = hex_to_rgba(cfg.grid_color, cfg.grid_alpha)
        cairo_set_source_rgba(cr, gr, gg, gb, ga)
        cairo_set_line_width(cr, 1.0)
        for s = 1, cfg.grid_steps do
            local gy = math.floor(base_y - (s / cfg.grid_steps) * plot_h) + 0.5
            cairo_move_to(cr, plot_x, gy)
            cairo_line_to(cr, plot_x + plot_w, gy)
        end
        cairo_stroke(cr)
    end

    -- Baseline
    local blr, blg, blb, bla = hex_to_rgba(cfg.baseline_color, cfg.baseline_alpha)
    cairo_set_source_rgba(cr, blr, blg, blb, bla)
    cairo_set_line_width(cr, 1.0)
    cairo_move_to(cr, plot_x, math.floor(base_y) + 0.5)
    cairo_line_to(cr, plot_x + plot_w, math.floor(base_y) + 0.5)
    cairo_stroke(cr)

    local n_clusters = #clusters
    local c_gap = cfg.cluster_gap
    local b_gap = cfg.bar_gap
    local cluster_w = math.max(4, (plot_w - c_gap * math.max(0, n_clusters - 1)) / n_clusters)

    -- Auto-compute label stride so dates don't collide when resized narrow
    local label_step = tonumber(cfg.label_step) or 0
    if label_step <= 0 then
        label_step = math.max(1, math.ceil(36 / math.max(1, cluster_w + c_gap)))
    end

    for ci, cl in ipairs(clusters) do
        local cx0 = plot_x + (ci - 1) * (cluster_w + c_gap)
        local n_bars = #cl.values
        local bar_w = math.max(2, (cluster_w - b_gap * math.max(0, n_bars - 1)) / math.max(1, n_bars))

        for si, raw_v in ipairs(cl.values) do
            local val = math.max(0, tonumber(raw_v) or 0)
            local frac = math.min(1.0, val / scale_max)
            local bar_h = val > 0 and math.max(cfg.zero_height, frac * plot_h) or cfg.zero_height
            local bar_x = cx0 + (si - 1) * (bar_w + b_gap)
            local bar_y = base_y - bar_h

            local idx = #st.bars + 1
            local is_hovered = cfg.hover_highlight and (st.hovered_idx == idx)
            st.bars[idx] = {
                x = bar_x,
                y = bar_y,
                w = bar_w,
                h = bar_h,
                hit_y = plot_y,
                hit_h = plot_h,
                label = cl.label,
                value = val,
                pct = frac * 100,
                series = si,
                cluster = ci,
            }

            local hex = cl.color or cfg.bar_color or cfg.palette[((si - 1) % #cfg.palette) + 1]
            local r, g, b, a = hex_to_rgba(hex, cfg.bar_alpha)
            if is_hovered then
                local max_c = math.max(r, g, b, 0.001)
                r, g, b, a = math.min(1, r / max_c), math.min(1, g / max_c), math.min(1, b / max_c), 1.0
            end

            draw_bar_rect(cr, bar_x, bar_y, bar_w, bar_h, cfg.bar_radius)
            cairo_set_source_rgba(cr, r, g, b, a)
            if is_hovered then
                cairo_fill_preserve(cr)
                cairo_set_source_rgba(cr, 1, 1, 1, 0.85)
                cairo_set_line_width(cr, 1.0)
                cairo_stroke(cr)
            else
                cairo_fill(cr)
            end

            if cfg.show_values and cfg.value_pos ~= "none" and bar_w >= 10 then
                local vtxt = format_num(val)
                if cfg.value_pos == "inside_bottom" then
                    if bar_h >= cfg.value_size + 6 then
                        draw_text_centered(cr, bar_x + bar_w * 0.5, base_y - cfg.value_size * 0.75, vtxt, cfg.font, cfg.value_size, cfg.value_color, 0.95, true)
                    elseif val > 0 then
                        draw_text_centered(cr, bar_x + bar_w * 0.5, bar_y - cfg.value_size * 0.7, vtxt, cfg.font, cfg.value_size, cfg.value_color, 0.85, false)
                    end
                elseif cfg.value_pos == "top" then
                    draw_text_centered(cr, bar_x + bar_w * 0.5, bar_y - cfg.value_size * 0.75, vtxt, cfg.font, cfg.value_size, cfg.value_color, 0.92, true)
                elseif cfg.value_pos == "below" then
                    draw_text_centered(cr, bar_x + bar_w * 0.5, base_y + cfg.value_size * 0.85, vtxt, cfg.font, cfg.value_size, cfg.value_color, 0.90, true)
                end
            end
        end

        if cfg.show_labels and ((ci - 1) % label_step == 0 or ci == n_clusters) then
            local ly = base_y + (cfg.show_values and cfg.value_pos == "below" and (cfg.value_size + 5) or 4) + cfg.label_size * 0.6
            draw_text_centered(cr, cx0 + cluster_w * 0.5, ly, cl.label, cfg.font, cfg.label_size, cfg.label_color, 0.90, false)
        end
    end

    draw_tooltip(cr, st, cfg)
    return { x = bx, y = by, w = bw, h = bh }
end
