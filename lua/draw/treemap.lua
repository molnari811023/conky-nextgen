--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[[[
lua/draw/treemap.lua — Interactive hierarchical Treemap (Baobab-style) via Cairo

Ported design & geometry logic from GNOME Baobab (baobab-treemap.vala / baobab-chart.vala):
- Alternating horizontal/vertical slice-and-dice layout with nested padding
- Smooth position-interpolated color wheel with depth intensity fade & max-channel hover highlight
- Auto-fitted centered labels (+ size sublabel) inside leaf rectangles
- Floating hover tooltip pill for small rectangles + item.hovered_info for external status bars
- Multi-level click drill-down, on_drill callback, right-click up, middle-click root,
  scroll wheel depth zoom, and optional reset_on_window_leave
]]--

--{{{
-- ## Treemap
--
-- Generic configurable rectangular tree visualizer. Works with the exact same
-- hierarchical data format as `draw/sunburst.lua`.
--
-- **Exposed/global functions:**
-- - `draw_treemap(cr, item)` — Renders a treemap chart and returns `{x, y, w, h}`.
--}}}

local TREEMAP_DEFAULT = {
    x = 0,
    y = 0,
    w = 380,
    h = 340,
    padding = 6,
    min_width = 3,
    min_height = 3,
    max_depth = 5,
    min_depth_limit = 1,
    max_depth_limit = 6,
    depth_fade = 0.30,
    color_mode = "baobab",
    palette = {
        "#ef2929", "#f57900", "#edd400",
        "#73d216", "#3465a4", "#75507b",
    },
    border_color = "#1b1e20",
    border_alpha = 0.20,
    border_width = 1.0,
    font = "Sans",
    label_size = 11,
    sublabel_size = 9.5,
    label_color = "#fcfcfc",
    sublabel_color = "#dce3ea",
    text_padding = 3,
    header_height = 0,
    layout = "slice", -- "slice" (Baobab alternating) or "squarified"
    show_tooltip = true,
    hover_highlight = true,
    scroll_zoom = true,
    reset_on_window_leave = false,
    interactive = true,
}

local TREEMAP_STATE = setmetatable({}, { __mode = "k" })

local function get_state(item)
    local st = TREEMAP_STATE[item]
    if not st then
        st = {
            drill_stack = {},
            rects = {},
            hovered_idx = nil,
            active_depth = nil,
            bx = 0,
            by = 0,
            bw = 380,
            bh = 340,
        }
        TREEMAP_STATE[item] = st
    end
    return st
end

local function hit_rect(st, ex, ey)
    -- Iterate in reverse so deepest child rectangle wins over its parent container
    for idx = #st.rects, 1, -1 do
        local r = st.rects[idx]
        if ex >= r.x and ex <= r.x + r.w and ey >= r.y and ey <= r.y + r.h then
            return idx, r.node, r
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

local function fit_text(cr, txt, max_w)
    if not txt or txt == "" or max_w <= 6 then return nil, 0, 0, 0, 0 end
    local ext = _text_ext or cairo_text_extents_t:create()
    local s = tostring(txt)
    cairo_text_extents(cr, s, ext)
    if ext.width <= max_w then
        return s, ext.width, ext.height, ext.x_bearing, ext.y_bearing
    end
    -- Binary-like trim from end
    local len = #s
    while len > 2 do
        len = len - 1
        local candidate = s:sub(1, len) .. ".."
        cairo_text_extents(cr, candidate, ext)
        if ext.width <= max_w then
            return candidate, ext.width, ext.height, ext.x_bearing, ext.y_bearing
        end
    end
    return nil, 0, 0, 0, 0
end

local function draw_rect_node(cr, rx, ry, rw, rh, r, g, b, a, border_rgba, border_w, is_hovered, node, cfg, show_text, fmt)
    local bw = border_w or 1.0
    local ix = math.floor(rx) + 0.5
    local iy = math.floor(ry) + 0.5
    local iw = math.max(1, math.floor(rw) - 1)
    local ih = math.max(1, math.floor(rh) - 1)

    cairo_rectangle(cr, ix, iy, iw, ih)
    cairo_set_source_rgba(cr, r, g, b, a)

    if border_rgba or is_hovered then
        cairo_fill_preserve(cr)
        if is_hovered then
            cairo_set_source_rgba(cr, 1, 1, 1, 0.90)
            cairo_set_line_width(cr, bw + 0.8)
        else
            cairo_set_source_rgba(cr, border_rgba[1], border_rgba[2], border_rgba[3], border_rgba[4])
            cairo_set_line_width(cr, bw)
        end
        cairo_stroke(cr)
    else
        cairo_fill(cr)
    end

    if not show_text then return end

    local pad = cfg.text_padding
    local avail_w = iw - pad * 2
    local avail_h = ih - pad * 2
    if avail_w < 18 or avail_h < cfg.label_size + 2 then return end

    cairo_select_font_face(cr, cfg.font, CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
    cairo_set_font_size(cr, cfg.label_size)
    local lbl, lw, lh, lxb, lyb = fit_text(cr, node.label or "", avail_w)
    if not lbl then return end

    local show_sub = avail_h >= (lh + cfg.sublabel_size + 6)
    local lr, lg, lb, la = hex_to_rgba(cfg.label_color, 0.96)
    cairo_set_source_rgba(cr, lr, lg, lb, la)

    if show_sub then
        local val_str = node.sublabel or fmt(node.value, node)
        local cy_top = iy + ih * 0.5 - cfg.sublabel_size * 0.55
        cairo_move_to(cr, ix + iw * 0.5 - (lw * 0.5 + lxb), cy_top - (lh * 0.5 + lyb))
        cairo_show_text(cr, lbl)

        cairo_select_font_face(cr, cfg.font, CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL)
        cairo_set_font_size(cr, cfg.sublabel_size)
        local slbl, sw, sh, sxb, syb = fit_text(cr, val_str, avail_w)
        if slbl then
            local sr, sg, sb, sa = hex_to_rgba(cfg.sublabel_color, 0.92)
            cairo_set_source_rgba(cr, sr, sg, sb, sa)
            local cy_bot = iy + ih * 0.5 + cfg.label_size * 0.60
            cairo_move_to(cr, ix + iw * 0.5 - (sw * 0.5 + sxb), cy_bot - (sh * 0.5 + syb))
            cairo_show_text(cr, slbl)
        end
    else
        cairo_move_to(cr, ix + iw * 0.5 - (lw * 0.5 + lxb), iy + ih * 0.5 - (lh * 0.5 + lyb))
        cairo_show_text(cr, lbl)
    end
end

local function squarify_worst(row_areas, side)
    if #row_areas == 0 or side <= 0 then return math.huge end
    local sum, max_a, min_a = 0, 0, math.huge
    for _, a in ipairs(row_areas) do
        sum = sum + a
        if a > max_a then max_a = a end
        if a < min_a then min_a = a end
    end
    if sum <= 0 or min_a <= 0 then return math.huge end
    local s2 = side * side
    local sum2 = sum * sum
    return math.max((s2 * max_a) / sum2, sum2 / (s2 * min_a))
end

local function layout_squarified(items, total_val, rx, ry, rw, rh)
    local out = {}
    if total_val <= 0 or rw <= 0 or rh <= 0 then return out end

    -- Sort descending by value for optimal squarification
    local sorted = {}
    for idx, n in ipairs(items) do
        local v = tonumber(n.value) or 0
        if v > 0 then
            sorted[#sorted + 1] = { node = n, value = v, orig_idx = idx }
        end
    end
    table.sort(sorted, function(a, b) return a.value > b.value end)

    local total_area = rw * rh
    local areas = {}
    for i, it in ipairs(sorted) do
        areas[i] = (it.value / total_val) * total_area
    end

    local cx, cy, cw, ch = rx, ry, rw, rh
    local i = 1
    while i <= #sorted do
        local horiz = (cw >= ch) -- lay out vertical column along left edge if wide, else horizontal row along top
        local side = horiz and ch or cw
        local row = { areas[i] }
        local row_items = { sorted[i] }
        local row_sum = areas[i]
        i = i + 1

        while i <= #sorted do
            local cand = {}
            for k, v in ipairs(row) do cand[k] = v end
            cand[#cand + 1] = areas[i]
            if squarify_worst(cand, side) <= squarify_worst(row, side) then
                row = cand
                row_items[#row_items + 1] = sorted[i]
                row_sum = row_sum + areas[i]
                i = i + 1
            else
                break
            end
        end

        if horiz then
            local col_w = row_sum / math.max(1, ch)
            local y_off = cy
            for k, it in ipairs(row_items) do
                local h_k = row[k] / math.max(0.001, col_w)
                out[#out + 1] = { node = it.node, orig_idx = it.orig_idx, frac = it.value / total_val, x = cx, y = y_off, w = col_w, h = h_k }
                y_off = y_off + h_k
            end
            cx = cx + col_w
            cw = math.max(0, cw - col_w)
        else
            local row_h = row_sum / math.max(1, cw)
            local x_off = cx
            for k, it in ipairs(row_items) do
                local w_k = row[k] / math.max(0.001, row_h)
                out[#out + 1] = { node = it.node, orig_idx = it.orig_idx, frac = it.value / total_val, x = x_off, y = cy, w = w_k, h = row_h }
                x_off = x_off + w_k
            end
            cy = cy + row_h
            ch = math.max(0, ch - row_h)
        end
    end

    return out
end

local function layout_slice(items, total_val, rx, ry, rw, rh, horiz)
    local out = {}
    if total_val <= 0 or rw <= 0 or rh <= 0 then return out end
    local cursor = 0
    for idx, node in ipairs(items) do
        local val = tonumber(node.value) or 0
        if val > 0 then
            local frac = val / total_val
            if horiz then
                out[#out + 1] = { node = node, orig_idx = idx, frac = frac, x = rx + cursor * rw, y = ry, w = frac * rw, h = rh }
            else
                out[#out + 1] = { node = node, orig_idx = idx, frac = frac, x = rx, y = ry + cursor * rh, w = rw, h = frac * rh }
            end
            cursor = cursor + frac
        end
    end
    return out
end

local function draw_container_header(cr, rx, ry, rw, header_h, node, cfg, fmt)
    local ix = math.floor(rx) + 1
    local iy = math.floor(ry) + 1
    local iw = math.max(1, math.floor(rw) - 2)
    cairo_set_source_rgba(cr, 0.05, 0.08, 0.12, 0.45)
    cairo_rectangle(cr, ix, iy, iw, header_h)
    cairo_fill(cr)

    local avail_w = iw - cfg.text_padding * 2
    if avail_w < 20 then return end
    cairo_select_font_face(cr, cfg.font, CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
    cairo_set_font_size(cr, math.min(cfg.label_size, 10.5))
    local title = string.format("%s · %s", tostring(node.label or ""), fmt(node.value, node))
    local lbl, _, lh, lxb, lyb = fit_text(cr, title, avail_w)
    if not lbl then
        lbl, _, lh, lxb, lyb = fit_text(cr, tostring(node.label or ""), avail_w)
    end
    if lbl then
        local lr, lg, lb, la = hex_to_rgba(cfg.label_color, 0.95)
        cairo_set_source_rgba(cr, lr, lg, lb, la)
        cairo_move_to(cr, ix + cfg.text_padding - lxb, iy + header_h * 0.5 - (lh * 0.5 + lyb))
        cairo_show_text(cr, lbl)
    end
end

local function render_baobab_slice(cr, nodes, cfg, st, depth, max_depth, p_area, parent_color, border_rgba, parent_idx, rel_path, fmt)
    if not nodes or #nodes == 0 or depth > max_depth then return 0 end

    local total = 0
    for _, n in ipairs(nodes) do
        total = total + math.max(0, tonumber(n.value) or 0)
    end
    if total <= 0 then return 0 end

    local pad = cfg.padding
    local horiz = (depth % 2) ~= 0
    local rel_start = 0
    local drawn_count = 0

    for i, node in ipairs(nodes) do
        local val = tonumber(node.value) or 0
        if val > 0 then
            local rel_size = val / total
            local rx, ry, rw, rh
            if horiz then
                local avail_w = p_area.w - pad
                rx = p_area.x + (rel_start * avail_w) + pad
                ry = p_area.y + pad
                rw = avail_w * rel_size
                rh = p_area.h - pad * 3
            else
                local avail_h = p_area.h - pad
                rx = p_area.x + pad
                ry = p_area.y + (rel_start * avail_h) + pad
                rw = p_area.w - pad * 3
                rh = avail_h * rel_size
            end
            rel_start = rel_start + rel_size

            if (rw - pad) >= cfg.min_width and (rh - pad) >= cfg.min_height then
                rx = math.floor(rx) + 0.5
                ry = math.floor(ry) + 0.5
                rw = math.floor(rw)
                rh = math.floor(rh)

                local dw = horiz and (rw - pad) or rw
                local dh = horiz and rh or (rh - pad)

                if dw >= cfg.min_width and dh >= cfg.min_height then
                    drawn_count = drawn_count + 1
                    local r_idx = #st.rects + 1
                    local is_hovered = cfg.hover_highlight and (st.hovered_idx == r_idx)
                    local has_children = node.children and #node.children > 0

                    local r, g, b, a
                    if node.color then
                        r, g, b, a = hex_to_rgba(node.color, node.alpha or 1.0)
                        if is_hovered then
                            local max_c = math.max(r, g, b, 0.001)
                            r, g, b = math.min(1, r / max_c), math.min(1, g / max_c), math.min(1, b / max_c)
                        end
                    elseif cfg.color_mode == "palette" then
                        local hex = parent_color or cfg.palette[((i - 1) % #cfg.palette) + 1]
                        local base_alpha = node.alpha or math.max(0.30, 1.0 - (depth - 1) * 0.12)
                        r, g, b, a = hex_to_rgba(hex, base_alpha)
                        if is_hovered then
                            r, g, b, a = math.min(1, r + 0.14), math.min(1, g + 0.14), math.min(1, b + 0.14), math.min(1, a + 0.15)
                        end
                    else
                        local rel_pos = horiz and ((rx - st.bx) / math.max(1, st.bw)) or ((ry - st.by) / math.max(1, st.bh))
                        r, g, b, a = get_baobab_color(cfg.palette, rel_pos, depth, max_depth, is_hovered, cfg.depth_fade)
                        if node.alpha then a = node.alpha end
                    end

                    local node_path = {}
                    if rel_path then
                        for _, k in ipairs(rel_path) do node_path[#node_path + 1] = k end
                    end
                    node_path[#node_path + 1] = node.label or node.id or i

                    st.rects[r_idx] = {
                        x = rx,
                        y = ry,
                        w = dw,
                        h = dh,
                        node = node,
                        parent_idx = parent_idx,
                        rel_path = node_path,
                        pct = rel_size * 100,
                        depth = depth,
                    }

                    local can_draw_children = has_children and (depth < max_depth)
                    draw_rect_node(cr, rx, ry, dw, dh, r, g, b, a, border_rgba, cfg.border_width, is_hovered, node, cfg, not can_draw_children, fmt)

                    if can_draw_children then
                        local branch_hex = node.color or parent_color or cfg.palette[((i - 1) % #cfg.palette) + 1]
                        local child_area = { x = rx, y = ry, w = rw, h = rh }
                        local child_drawn = render_baobab_slice(cr, node.children, cfg, st, depth + 1, max_depth, child_area, branch_hex, border_rgba, r_idx, node_path, fmt)
                        if child_drawn == 0 then
                            draw_rect_node(cr, rx, ry, dw, dh, r, g, b, a, border_rgba, cfg.border_width, is_hovered, node, cfg, true, fmt)
                        end
                    end
                end
            end
        end
    end

    return drawn_count
end

local function render_treemap_nodes(cr, nodes, cfg, st, depth, max_depth, px, py, pw, ph, parent_color, border_rgba, parent_idx, rel_path, fmt)
    if cfg.layout ~= "squarified" and depth == 1 then
        local pad = cfg.padding
        local root_area = {
            x = px - pad * 0.5,
            y = py - pad * 0.5,
            w = pw + pad * 2,
            h = ph + pad * 2,
        }
        return render_baobab_slice(cr, nodes, cfg, st, 1, max_depth, root_area, parent_color, border_rgba, parent_idx, rel_path, fmt)
    end
    if not nodes or #nodes == 0 or depth > max_depth then return 0 end

    local total = 0
    for _, n in ipairs(nodes) do
        total = total + math.max(0, tonumber(n.value) or 0)
    end
    if total <= 0 then return 0 end

    local pad = cfg.padding
    local inner_x = px + pad
    local inner_y = py + pad
    local inner_w = math.max(0, pw - pad * 2)
    local inner_h = math.max(0, ph - pad * 2)
    local horiz = (depth % 2) ~= 0

    local boxes = (cfg.layout == "slice")
        and layout_slice(nodes, total, inner_x, inner_y, inner_w, inner_h, horiz)
        or layout_squarified(nodes, total, inner_x, inner_y, inner_w, inner_h)

    local drawn_count = 0

    for _, box in ipairs(boxes) do
        local node = box.node
        local i = box.orig_idx
        local rx, ry, rw, rh = box.x, box.y, box.w, box.h

        if rw >= cfg.min_width and rh >= cfg.min_height then
            drawn_count = drawn_count + 1
            local r_idx = #st.rects + 1
            local is_hovered = cfg.hover_highlight and (st.hovered_idx == r_idx)
            local has_children = node.children and #node.children > 0

            local r, g, b, a
            if node.color then
                r, g, b, a = hex_to_rgba(node.color, node.alpha or 1.0)
                if is_hovered then
                    local max_c = math.max(r, g, b, 0.001)
                    r, g, b = math.min(1, r / max_c), math.min(1, g / max_c), math.min(1, b / max_c)
                end
            elseif cfg.color_mode == "palette" then
                local hex = parent_color or cfg.palette[((i - 1) % #cfg.palette) + 1]
                local base_alpha = node.alpha or math.max(0.30, 1.0 - (depth - 1) * 0.12)
                r, g, b, a = hex_to_rgba(hex, base_alpha)
                if is_hovered then
                    r, g, b, a = math.min(1, r + 0.14), math.min(1, g + 0.14), math.min(1, b + 0.14), math.min(1, a + 0.15)
                end
            else
                local rel_pos = horiz and (((rx - st.bx) / math.max(1, st.bw)) * 2.0) or (((ry - st.by) / math.max(1, st.bh)) * 2.0)
                r, g, b, a = get_baobab_color(cfg.palette, rel_pos, depth, max_depth, is_hovered, cfg.depth_fade)
                if node.alpha then a = node.alpha end
            end

            local node_path = {}
            if rel_path then
                for _, k in ipairs(rel_path) do node_path[#node_path + 1] = k end
            end
            node_path[#node_path + 1] = node.label or node.id or i

            st.rects[r_idx] = {
                x = rx,
                y = ry,
                w = rw,
                h = rh,
                node = node,
                parent_idx = parent_idx,
                rel_path = node_path,
                pct = box.frac * 100,
                depth = depth,
            }

            local can_draw_children = has_children and (depth < max_depth) and ((rw - pad * 2) >= cfg.min_width) and ((rh - pad * 2) >= cfg.min_height)
            draw_rect_node(cr, rx, ry, rw, rh, r, g, b, a, border_rgba, cfg.border_width, is_hovered, node, cfg, not can_draw_children, fmt)

            if can_draw_children then
                local hdr_h = 0
                if cfg.header_height > 0 and rw >= 50 and rh >= (cfg.header_height + cfg.min_height + pad * 2) then
                    hdr_h = cfg.header_height
                    draw_container_header(cr, rx, ry, rw, hdr_h, node, cfg, fmt)
                end
                local branch_hex = node.color or parent_color or cfg.palette[((i - 1) % #cfg.palette) + 1]
                local child_drawn = render_treemap_nodes(cr, node.children, cfg, st, depth + 1, max_depth, rx, ry + hdr_h, rw, rh - hdr_h, branch_hex, border_rgba, r_idx, node_path, fmt)
                if child_drawn == 0 then
                    draw_rect_node(cr, rx, ry, rw, rh, r, g, b, a, border_rgba, cfg.border_width, is_hovered, node, cfg, true, fmt)
                end
            end
        end
    end

    return drawn_count
end

local function draw_hover_tooltip(cr, st, cfg, fmt)
    if not cfg.show_tooltip or type(st.hovered_idx) ~= "number" then return end
    local r = st.rects[st.hovered_idx]
    if not r or not r.node then return end

    local name = (r.rel_path and #r.rel_path > 0) and table.concat(r.rel_path, " / ") or tostring(r.node.label or "")
    if #name > 44 then name = "..." .. name:sub(#name - 40) end
    local val_str = r.node.sublabel or fmt(r.node.value, r.node)
    local text = string.format("%s  ·  %s  (%.1f%%)", name, val_str, r.pct or 0)

    cairo_select_font_face(cr, cfg.font, CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
    cairo_set_font_size(cr, 10)
    local ext = _text_ext or cairo_text_extents_t:create()
    cairo_text_extents(cr, text, ext)

    local pad_x, pad_y = 8, 5
    local bw = ext.width + pad_x * 2
    local bh = ext.height + pad_y * 2

    local tx = r.x + r.w * 0.5 - bw * 0.5
    local ty = r.y - bh - 6
    if ty < st.by + 2 then
        ty = math.min(st.by + st.bh - bh - 2, r.y + 6)
    end
    tx = math.max(st.bx + 2, math.min(st.bx + st.bw - bw - 2, tx))

    cairo_set_source_rgba(cr, 0.06, 0.09, 0.14, 0.93)
    cairo_rectangle(cr, math.floor(tx), math.floor(ty), math.ceil(bw), math.ceil(bh))
    cairo_fill_preserve(cr)
    cairo_set_source_rgba(cr, 0.36, 0.78, 1.0, 0.85)
    cairo_set_line_width(cr, 1.0)
    cairo_stroke(cr)

    cairo_set_source_rgba(cr, 0.96, 0.98, 1.0, 1.0)
    cairo_move_to(cr, math.floor(tx) + pad_x - ext.x_bearing, math.floor(ty) + pad_y - ext.y_bearing)
    cairo_show_text(cr, text)
end

local function ensure_mouse_hooks(item, cfg)
    local st = get_state(item)
    if st.hooks_attached then return end
    st.hooks_attached = true

    local function update_hover(ev)
        if not ev then return end
        local idx, node, rect = hit_rect(st, ev.x, ev.y)
        st.hovered_idx = idx
        item.hovered_info = rect and { node = node, pct = rect.pct } or nil
        if idx and node and type(item.on_hover) == "function" then
            item.on_hover(node, rect and rect.pct or 0, item)
        end
    end

    if not item.hover then item.hover = update_hover end
    if not item.hover_move then item.hover_move = update_hover end

    if not item.reset_drill then
        item.reset_drill = function()
            st.drill_stack = {}
            st.hovered_idx = nil
            item.hovered_info = nil
        end
    end

    if not item.leave then
        item.leave = function(ev)
            st.hovered_idx = nil
            item.hovered_info = nil
            if cfg.reset_on_window_leave and ev and ev.type == "mouse_leave" and #st.drill_stack > 0 then
                st.drill_stack = {}
            end
        end
    end

    if not item.drill_into then
        item.drill_into = function(node, rel_path)
            if not node then return end
            local has_children = node.children and #node.children > 0
            if has_children or (node.can_drill == true and type(item.on_drill) == "function") then
                if rel_path and #rel_path > 0 then
                    for _, k in ipairs(rel_path) do
                        st.drill_stack[#st.drill_stack + 1] = k
                    end
                else
                    st.drill_stack[#st.drill_stack + 1] = node.label or node.id or #st.drill_stack + 1
                end
                st.hovered_idx = nil
                item.hovered_info = nil
                if not has_children and type(item.on_drill) == "function" then
                    item.on_drill(node, st.drill_stack, item)
                end
            end
        end
    end

    if not item.drill_up then
        item.drill_up = function()
            if #st.drill_stack > 0 then
                table.remove(st.drill_stack)
                st.hovered_idx = nil
                item.hovered_info = nil
            end
        end
    end

    if not item.click then
        item.click = function(ev)
            if not ev then return end
            local _, node, rect = hit_rect(st, ev.x, ev.y)
            if not node then return end
            if type(node.click) == "function" then
                node.click(node, item)
                return
            end
            if type(item.on_click) == "function" then
                item.on_click(node, item)
                return
            end
            item.drill_into(node, rect and rect.rel_path)
        end
    end

    if not item.rclick then
        item.rclick = function()
            item.drill_up()
        end
    end

    if not item.mclick then
        item.mclick = function()
            if #st.drill_stack > 0 then
                st.drill_stack = {}
                st.hovered_idx = nil
                item.hovered_info = nil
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

function draw_treemap(cr, item)
    if not conky_window then return end

    local cfg = {}
    for k, v in pairs(TREEMAP_DEFAULT) do cfg[k] = v end
    for k, v in pairs(item) do cfg[k] = v end

    local bx = tonumber(cfg.x) or 0
    local by = tonumber(cfg.y) or 0
    local bw = tonumber(cfg.w or cfg.width) or TREEMAP_DEFAULT.w
    local bh = tonumber(cfg.h or cfg.height) or TREEMAP_DEFAULT.h

    if not item.w and not item.width then item.w = bw end
    if not item.h and not item.height then item.h = bh end

    local st = get_state(item)
    if not st.active_depth then
        st.active_depth = cfg.max_depth
    end
    local active_depth = math.max(cfg.min_depth_limit, math.min(cfg.max_depth_limit, st.active_depth))
    st.active_depth = active_depth
    st.bx, st.by, st.bw, st.bh = bx, by, bw, bh
    st.rects = {}

    if cfg.interactive then
        ensure_mouse_hooks(item, cfg)
    end

    local tree = type(cfg.data) == "function" and cfg.data() or cfg.data
    if type(tree) ~= "table" or not tree.children then
        return { x = bx, y = by, w = bw, h = bh }
    end

    local active_root, stale = resolve_drill_root(tree, st.drill_stack)
    if stale then st.drill_stack = {} end
    item.active_root = active_root
    item.drill_stack = st.drill_stack

    local fmt = type(cfg.format_value) == "function" and cfg.format_value or default_format_value
    local border_rgba = cfg.border_color and { hex_to_rgba(cfg.border_color, cfg.border_alpha) } or nil

    render_treemap_nodes(cr, active_root.children, cfg, st, 1, active_depth, bx, by, bw, bh, nil, border_rgba, nil, nil, fmt)
    draw_hover_tooltip(cr, st, cfg, fmt)

    return { x = bx, y = by, w = bw, h = bh }
end
