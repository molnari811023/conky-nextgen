--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[[[
lua/core/mouse.lua — mouse interaction: hit testing, hover tracking, click/scroll actions

Implements conky_on_mouse() as the single mouse event callback. It performs
hit testing against clickable items and the tracked set of visible groups,
tracks group hover enter/leave transitions, routes clicks (element, global,
or modifier+global) and scrolls (with Ctrl/Shift/Alt variants) to the
corresponding MOUSE_* action callbacks, and writes a debug log.
]]--

--{{{
-- ## Mouse
--
-- Conky mouse event handling. on_event() interprets each incoming event
-- (mouse_enter/leave, move, scroll, button_down/up): it detects group
-- hover changes, hit-tests items for click_view/click handling, and fires
-- global MOUSE_* actions where modifiers or unfilled elements apply. Left
-- clicks handled by an element on button_down are suppressed on button_up so
-- the global click does not also fire.
--
-- **Exposed/global functions:**
-- - `conky_on_mouse(event)` — callback entry point that dispatches to the internal handler
-- - `register_clickable_area(x, y, w, h, action)` — declare a Cairo-free clickable rectangle
-- - `conky_register_clickable_area("x,y,w,h", action)` — text-callable variant
--   (`${lua conky_register_clickable_area 0,0,100,100 view:main}`)
-- - `clear_clickable_areas()` — drop all registered clickable areas
--
-- **Clickable areas (Cairo-free):**
-- The draw-item/group machinery only exists for Cairo-drawn widgets. A plain
-- (text/Cairo-free) widget has no items to hit-test, so it registers explicit
-- rectangles via `register_clickable_area()`. They are window-relative and are
-- tested before the draw items, so the same `lua_mouse_hook` callback drives
-- both kinds of widgets.
--
-- `action` may be:
-- - a function(event) — called with the mouse event
-- - a string "view:<name>" — switches to that view
-- - a string "toggle:<name>" — toggles between <name> and the base view (_VIEWS[1])
-- - a plain string — executed as a shell command (os.execute)
--
-- **Config/globals used:**
-- - `GROUP_OFFSETS`, `draw`, `compute_group_height` — layout geometry for hit tracking
-- - `evaluate_draw_me`, `draw_allowed`, `switch_view` — visibility and view helpers
-- - `MOUSE_ENTER_ACTION`, `MOUSE_LEAVE_ACTION`,
--   `MOUSE_HOVER_IN_GROUP_ACTION`, `MOUSE_HOVER_LEAVE_GROUP_ACTION`,
--   `MOUSE_HOVER_IN_CONKY_WINDOW_ACTION` — enter/leave/hover callbacks
-- - `MOUSE_SCROLL_UP/DOWN/LEFT/RIGHT`, `MOUSE_CTRL_*`, `MOUSE_SHIFT_*`,
--   `MOUSE_ALT_*`, `MOUSE_CLICK_LEFT/RIGHT/MIDDLE/BACK/FORWARD`,
--   `MOUSE_CTRL_CLICK/SHIFT_CLICK/ALT_CLICK` — action callbacks
--}}}

_MOUSE_DEBUG = _MOUSE_DEBUG or false
local dbg_file = nil

local last_hovered_group = nil

-- Last item under the cursor (for item-level hover/leave transitions).
local last_hovered_item = nil
local last_hovered_owner = nil

-- Clickable areas for Cairo-free widgets (window-relative rectangles).
local CLICKABLE_AREAS = {}

-- Left button press: if an element handled the click (click_view/click),
-- then on release the global MOUSE_CLICK_* must not fire too.
local left_down_handled = false

-- Active drag state: item being dragged + the item's drag function.
local drag_item = nil
local drag_fn = nil
local drag_pending_item = nil
local drag_pending_fn = nil
local drag_start_x = 0
local drag_start_y = 0
local drag_last_x = 0
local drag_last_y = 0

local function is_group_draggable(group_name)
    if not group_name or not _GROUPS then return false end
    for _, g in ipairs(_GROUPS) do
        if g.name == group_name and g.draggable == true then
            return true
        end
    end
    return false
end

local function resolve_drag_fn(item)
    if not item then return nil end
    if item.drag then return item.drag end
    if item.type == "background" and is_group_draggable(item.group) then
        return "group"
    end
    return nil
end

local function run_drag_action(fn, item, event)
    if not fn then return end
    event.drag_item = item
    event.group = event.group or (item and item.group)
    if fn == "group" then
        local gname = item and item.group
        if not gname or not _GROUPS or not GROUP_OFFSETS then return end
        local idx = nil
        for i, g in ipairs(_GROUPS) do
            if g.name == gname then idx = i; break end
        end
        if not idx then return end
        local ey = event.y or 0
        if idx > 1 then
            local prev_name = _GROUPS[idx - 1].name
            local prev = GROUP_OFFSETS[prev_name]
            if prev and prev.visible and ey < prev.y + (prev.height or 0) * 0.5 then
                reorder_group(gname, -1)
                return
            end
        end
        if idx < #_GROUPS then
            local next_name = _GROUPS[idx + 1].name
            local nxt = GROUP_OFFSETS[next_name]
            if nxt and nxt.visible and ey > nxt.y + (nxt.height or 0) * 0.5 then
                reorder_group(gname, 1)
                return
            end
        end
    elseif fn == "group_free" then
        local gname = item and item.group
        if gname and set_group_offset then
            set_group_offset(gname, event.dx or 0, event.dy or 0)
        end
    elseif type(fn) == "function" then
        fn(event)
    elseif type(fn) == "string" then
        os.execute(fn)
    end
end

local function log(msg)
    if not (_MOUSE_DEBUG or os.getenv("CONKY_MOUSE_DEBUG") == "1") then
        return
    end
    if not dbg_file then
        dbg_file = io.open("/tmp/conky_mouse.log", "w")
    end
    if dbg_file then
        dbg_file:write(os.date("%H:%M:%S") .. " " .. msg .. "\n")
        dbg_file:flush()
    end
end

------------------------------------------------------------
-- Helper: invoke action callback
------------------------------------------------------------

local function call_action(action, event)
    if not action then return false end
    if type(action) == "function" then
        action(event)
    elseif type(action) == "string" then
        os.execute(action)
    end
    return true
end

------------------------------------------------------------
-- Determine group from mouse position
------------------------------------------------------------

local function get_group_at(ex, ey)
    for name, info in pairs(GROUP_OFFSETS) do
        if info.visible then
            local gy = info.y
            local gh = compute_group_height(name, draw)
            if ey >= gy and ey <= gy + gh then
                return name, gy
            end
        end
    end
    return nil, nil
end

------------------------------------------------------------
-- Hit testing
------------------------------------------------------------

local function hit_test(ex, ey)
    -- clickable areas first (Cairo-free widgets have no draw items)
    for i = #CLICKABLE_AREAS, 1, -1 do
        local a = CLICKABLE_AREAS[i]
        if ex >= a.x and ex <= a.x + a.w and ey >= a.y and ey <= a.y + a.h then
            return { click_view = a.click_view, click = a.click, toggle_view = a.toggle_view }
        end
    end

    for i = #draw, 1, -1 do
        local item = draw[i]

        if item.click or item.click_view or item.toggle_view or item.expand or resolve_drag_fn(item) or item.rclick or item.mclick or item.scroll or item.scroll_up or item.scroll_down or item.hover or item.leave then
            if not evaluate_draw_me(item.draw_me) then goto continue end
            if not draw_allowed(item.view, item.group) then goto continue end

            local gname = item.group
            local gx = GROUP_OFFSETS[gname] and GROUP_OFFSETS[gname].x or 0
            local gy = GROUP_OFFSETS[gname] and GROUP_OFFSETS[gname].y or 0

            local function val(v, def)
                if type(v) == "function" then v = v() end
                return v ~= nil and v or def
            end

            local ix = val(item.x, 0) + gx
            local iy = val(item.y, 0) + gy
            local iw = val(item.w, val(item.width, 100))
            local ih = val(item.h, val(item.height, 0))
            if ih == 0 or ih == nil then
                if item.type == "sunburst" then
                    local r = (item.inner_radius or 42) + (item.max_depth or 4) * ((item.ring_width or 22) + (item.ring_gap or 2))
                    iw = (item.w or item.width) or (r * 2)
                    ih = r * 2
                else
                    ih = (item.radius and item.radius * 2) or 20
                end
            end
            if item.type == "background" then
                local bw = val(item.w, val(item.width, 0))
                local bh = val(item.h, val(item.height, 0))
                if bw == 0 and conky_window then iw = conky_window.width end
                if bh == 0 then
                    ih = (GROUP_OFFSETS[gname] and GROUP_OFFSETS[gname].height) or ih
                end
            end

            if ex >= ix and ex <= ix + iw and ey >= iy and ey <= iy + ih then
                return item
            end
        end
        ::continue::
    end
    return nil
end

------------------------------------------------------------
-- Scroll handling (with modifiers)
------------------------------------------------------------

local function handle_scroll(event)
    local dir = event.direction
    local mods = event.mods or {}

    if not (mods.control or mods.shift or mods.alt) and event.x and event.y then
        local si = hit_test(event.x, event.y)
        if si then
            if dir == "up" and si.scroll_up then
                log("running item scroll_up")
                call_action(si.scroll_up, event)
                return true
            elseif dir == "down" and si.scroll_down then
                log("running item scroll_down")
                call_action(si.scroll_down, event)
                return true
            elseif si.scroll then
                log("running item scroll: " .. tostring(dir))
                call_action(si.scroll, event)
                return true
            end
        end
    end

    if mods.control then
        if dir == "up"    then return call_action(MOUSE_CTRL_SCROLL_UP, event) end
        if dir == "down"  then return call_action(MOUSE_CTRL_SCROLL_DOWN, event) end
    elseif mods.shift then
        if dir == "up"    then return call_action(MOUSE_SHIFT_SCROLL_UP, event) end
        if dir == "down"  then return call_action(MOUSE_SHIFT_SCROLL_DOWN, event) end
    elseif mods.alt then
        if dir == "up"    then return call_action(MOUSE_ALT_SCROLL_UP, event) end
        if dir == "down"  then return call_action(MOUSE_ALT_SCROLL_DOWN, event) end
    end

    if dir == "up"    then return call_action(MOUSE_SCROLL_UP, event) end
    if dir == "down"  then return call_action(MOUSE_SCROLL_DOWN, event) end
    if dir == "left"  then return call_action(MOUSE_SCROLL_LEFT, event) end
    if dir == "right" then return call_action(MOUSE_SCROLL_RIGHT, event) end
    return false
end

------------------------------------------------------------
-- Left click (hit test)
------------------------------------------------------------

local function handle_left_click(event)
    local item = hit_test(event.x, event.y)
    if item then
        local dfn = resolve_drag_fn(item)
        local has_click = (item.toggle_view or item.click_view or item.expand or item.click) ~= nil

        if dfn and not has_click then
            drag_item = item
            drag_fn = dfn
            drag_start_x = event.x or 0
            drag_start_y = event.y or 0
            drag_last_x = drag_start_x
            drag_last_y = drag_start_y
            event.dx, event.dy, event.total_dx, event.total_dy = 0, 0, 0, 0
            log("starting drag on item")
            run_drag_action(drag_fn, drag_item, event)
            return true
        end

        if dfn and has_click then
            drag_pending_item = item
            drag_pending_fn = dfn
            drag_start_x = event.x or 0
            drag_start_y = event.y or 0
            drag_last_x = drag_start_x
            drag_last_y = drag_start_y
        end

        if item.expand then
            local target_group = (type(item.expand) == "string") and item.expand or item.group
            if target_group and toggle_group_expand then
                log("toggle group expand: " .. tostring(target_group))
                toggle_group_expand(target_group)
                return true
            end
        elseif item.toggle_view then
            local base = (_VIEWS and _VIEWS[1] and _VIEWS[1].name) or "main"
            local nextv = (current_view == item.toggle_view) and base or item.toggle_view
            log("toggle view to: " .. tostring(nextv))
            switch_view(nextv)
            return true
        elseif item.click_view then
            log("switching view to: " .. tostring(item.click_view))
            switch_view(item.click_view)
            return true
        elseif item.click then
            if type(item.click) == "string" then
                local eg = item.click:match("^expand:(.+)$")
                if eg or item.click == "expand" then
                    local tg = eg or item.group
                    if tg and toggle_group_expand then
                        toggle_group_expand(tg)
                        return true
                    end
                end
            end
            log("running click action")
            call_action(item.click, event)
            return true
        end
    end
    return false
end

------------------------------------------------------------
-- Global click handling (click not on an element)
------------------------------------------------------------

local function handle_global_click(event)
    local mods = event.mods or {}

    if mods.control then
        return call_action(MOUSE_CTRL_CLICK, event)
    elseif mods.shift then
        return call_action(MOUSE_SHIFT_CLICK, event)
    elseif mods.alt then
        return call_action(MOUSE_ALT_CLICK, event)
    end

    local btn = event.button
    if btn == "left"    then return call_action(MOUSE_CLICK_LEFT, event) end
    if btn == "right"   then return call_action(MOUSE_CLICK_RIGHT, event) end
    if btn == "middle"  then return call_action(MOUSE_CLICK_MIDDLE, event) end
    if btn == "back"    then return call_action(MOUSE_CLICK_BACK, event) end
    if btn == "forward" then return call_action(MOUSE_CLICK_FORWARD, event) end
    return false
end

------------------------------------------------------------
-- Event handling
------------------------------------------------------------

local function on_event(event)
    if not event then return false end

    log("event: type=" .. tostring(event.type) .. " button=" .. tostring(event.button) ..
        " x=" .. tostring(event.x) .. " y=" .. tostring(event.y) ..
        " dir=" .. tostring(event.direction) ..
        " mods=" .. tostring(event.mods and "yes" or "no"))

    -- dump mods if present
    if event.mods then
        local m = event.mods
        log("  mods: shift=" .. tostring(m.shift) .. " ctrl=" .. tostring(m.control) ..
            " alt=" .. tostring(m.alt) .. " super=" .. tostring(m.super))
    end

    --------------------------------------------------------
    -- mouse_enter
    --------------------------------------------------------
    if event.type == "mouse_enter" then
        call_action(MOUSE_ENTER_ACTION, event)
        call_action(MOUSE_HOVER_IN_CONKY_WINDOW_ACTION, event)
        return false
    end

    --------------------------------------------------------
    -- mouse_leave
    --------------------------------------------------------
    if event.type == "mouse_leave" then
        if drag_item and drag_item.drag_end then
            call_action(drag_item.drag_end, event)
        end
        drag_item = nil
        drag_fn = nil
        drag_pending_item = nil
        drag_pending_fn = nil
        if last_hovered_group then
            event.group = last_hovered_group
            call_action(MOUSE_HOVER_LEAVE_GROUP_ACTION, event)
        end
        -- item-level leave
        if last_hovered_owner and last_hovered_owner.leave then
            call_action(last_hovered_owner.leave, event)
        end
        last_hovered_item = nil
        last_hovered_owner = nil
        call_action(MOUSE_LEAVE_ACTION, event)
        last_hovered_group = nil
        return false
    end

    --------------------------------------------------------
    -- mouse_move
    --------------------------------------------------------
    if event.type == "mouse_move" then
        if not drag_item and drag_pending_item and drag_pending_fn then
            local dist_x = math.abs((event.x or 0) - drag_start_x)
            local dist_y = math.abs((event.y or 0) - drag_start_y)
            if dist_x >= 4 or dist_y >= 4 then
                drag_item = drag_pending_item
                drag_fn = drag_pending_fn
                drag_pending_item = nil
                drag_pending_fn = nil
                log("promoted pending drag on item")
            end
        end
        if drag_item and drag_fn then
            local ex, ey = event.x or 0, event.y or 0
            event.dx = ex - drag_last_x
            event.dy = ey - drag_last_y
            event.total_dx = ex - drag_start_x
            event.total_dy = ey - drag_start_y
            drag_last_x, drag_last_y = ex, ey
            log("drag move x=" .. tostring(ex) .. " y=" .. tostring(ey))
            run_drag_action(drag_fn, drag_item, event)
            return true
        end
        -- item-level hover/leave transitions; items may share a hover_group
        -- so moving within a popup+trigger keep the group active.
        local hovered = hit_test(event.x, event.y)
        local ident = hovered and (hovered.hover_group or hovered) or nil
        if ident ~= last_hovered_item then
            if last_hovered_owner and last_hovered_owner.leave then
                log("hover leave item")
                call_action(last_hovered_owner.leave, event)
            end
            last_hovered_item = ident
            last_hovered_owner = hovered
            if hovered and hovered.hover then
                log("hover in item")
                call_action(hovered.hover, event)
            end
        end
        if hovered and hovered.hover_move then
            call_action(hovered.hover_move, event)
        end
        local new_group = get_group_at(event.x, event.y)
        if new_group ~= last_hovered_group then
            if last_hovered_group then
                event.group = last_hovered_group
                call_action(MOUSE_HOVER_LEAVE_GROUP_ACTION, event)
            end
            last_hovered_group = new_group
            if new_group then
                event.group = new_group
                call_action(MOUSE_HOVER_IN_GROUP_ACTION, event)
            end
        end
        return false
    end

    --------------------------------------------------------
    -- mouse_scroll
    --------------------------------------------------------
    if event.type == "mouse_scroll" then
        return handle_scroll(event)
    end

    --------------------------------------------------------
    -- button_down
    --------------------------------------------------------
    if event.type == "button_down" then
        local mods = event.mods or {}
        local has_mod = mods.control or mods.shift or mods.alt or mods.super

        -- modifier + click → global action (priority)
        if has_mod then
            return handle_global_click(event)
        end

        -- left click → element hit test
        if event.button == "left" then
            left_down_handled = handle_left_click(event)
            return left_down_handled
        end

        -- other button → element rclick/mclick or global action
        if event.button == "right" then
            local ri = hit_test(event.x, event.y)
            if ri and ri.rclick then
                log("running right-click on item")
                call_action(ri.rclick, event)
                return true
            end
        elseif event.button == "middle" then
            local mi = hit_test(event.x, event.y)
            if mi and mi.mclick then
                log("running middle-click on item")
                call_action(mi.mclick, event)
                return true
            end
        end
        return handle_global_click(event)
    end

    --------------------------------------------------------
    -- button_up (release)
    --------------------------------------------------------
    if event.type == "button_up" then
        if event.button == "left" then
            if drag_item and drag_item.drag_end then
                call_action(drag_item.drag_end, event)
            end
            drag_item = nil
            drag_fn = nil
            drag_pending_item = nil
            drag_pending_fn = nil
            local handled = left_down_handled
            left_down_handled = false
            -- element already handled the left click (button_down) → do not fire globally
            if handled then return false end
            return handle_global_click(event)
        end
        -- non-left buttons already fired their global action on button_down;
        -- firing again on release would double-toggle (e.g. mute).
        return false
    end

    return false
end

------------------------------------------------------------
-- Conky callback
------------------------------------------------------------

function conky_on_mouse(event)
    return on_event(event)
end

------------------------------------------------------------
-- Clickable areas (Cairo-free interaction)
------------------------------------------------------------

function register_clickable_area(x, y, w, h, action)
    local a = { x = x, y = y, w = w, h = h }
    if type(action) == "table" then
        a.click_view = action.click_view
        a.click = action.click
    elseif type(action) == "function" then
        a.click = action
    elseif type(action) == "string" then
        local name = action:match("^toggle:(.+)$")
        if name then
            a.toggle_view = name
        else
            name = action:match("^view:(.+)$")
            if name then
                a.click_view = name
            else
                a.click = action
            end
        end
    end
    CLICKABLE_AREAS[#CLICKABLE_AREAS + 1] = a
end

-- Text-callable variant: ${lua conky_register_clickable_area 0,0,100,100 view:main}
-- The rect arrives as a single "x,y,w,h" string because ${lua} splits args
-- on spaces and passes them as strings. Any extra args are rejoined into a
-- shell command (e.g. ${lua conky_register_clickable_area 0,0,100,100 notify-send hello}).
function conky_register_clickable_area(rect, ...)
    if type(rect) ~= "string" then
        return ""
    end
    local x, y, w, h = rect:match("^(%-?%d+),%s*(%-?%d+),%s*(%-?%d+),%s*(%-?%d+)$")
    if not x then
        return ""
    end
    local args = { ... }
    local action
    if args[1] and (args[1]:match("^toggle:") or args[1]:match("^view:")) then
        action = args[1]
        args = nil
    end
    register_clickable_area(tonumber(x), tonumber(y), tonumber(w), tonumber(h), action or (args and #args > 0 and table.concat(args, " ") or nil))
    return ""
end

function clear_clickable_areas()
    CLICKABLE_AREAS = {}
end

-- text-callable alias: ${lua conky_clear_clickable_areas}
function conky_clear_clickable_areas()
    clear_clickable_areas()
    return ""
end
