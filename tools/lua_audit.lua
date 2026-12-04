--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
-- tools/lua_audit.lua
-- Audits Lua modules and root widget scripts: lists global/local functions,
-- detects duplicated global function names, checks for forbidden pcall/xpcall
-- guards, and reports per-file line counts.
--
-- Usage:
--   lua tools/lua_audit.lua [dir] [--summary] [--check]

local lfs = require("lfs")
local tool_dir = debug.getinfo(1, "S").source:match("@?(.*/)") or "./"
local project_dir = tool_dir .. "../"

-- Parse CLI flags
local target_dir = nil
local summary_only = false
local strict_check = false
for i = 1, #arg do
    local a = arg[i]
    if a == "--summary" or a == "-s" then
        summary_only = true
    elseif a == "--check" or a == "-c" then
        strict_check = true
    elseif a:sub(1, 1) ~= "-" and not target_dir then
        target_dir = a
    end
end

-- ANSI colors (disabled when piped or NO_COLOR is set)
local TERM = os.getenv("TERM") or ""
local color = (os.getenv("NO_COLOR") == nil) and TERM ~= "" and TERM ~= "dumb"
local ANSI = {
    bold = "\27[1m",
    cyan = "\27[36m",
    green = "\27[32m",
    yellow = "\27[33m",
    red = "\27[31m",
    dim = "\27[2m",
    reset = "\27[0m",
}
local function c(code, s)
    if not color then return s end
    return ANSI[code] .. s .. ANSI.reset
end

local function analyze_file(path)
    local local_funcs = {}
    local global_funcs = {}
    local pcalls = {}

    local f = io.open(path, "r")
    if not f then return local_funcs, global_funcs, pcalls, 0 end
    local text = f:read("*a") or ""
    f:close()

    local line_no = 0
    local in_block_comment = false
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        line_no = line_no + 1
        local trimmed = line:match("^%s*(.-)%s*$")
        if in_block_comment then
            if trimmed:find("%]%]") then
                in_block_comment = false
            end
        elseif trimmed:match("^%-%-%[%[") then
            if not trimmed:find("%]%]") then
                in_block_comment = true
            end
        elseif not trimmed:match("^%-%-") then
            -- Strip trailing inline comment before checking pcall/xpcall
            local code = line:gsub("%-%-.*$", "")
            if code:match("%f[%w_]x?pcall%s*%(") then
                pcalls[#pcalls + 1] = { line = line_no, text = trimmed }
            end
        end
    end
    local line_count = math.max(0, line_no - 1)

    for fn in text:gmatch("local%s+function%s+([%w_]+)%s*%(") do
        table.insert(local_funcs, fn)
    end

    local no_local = text:gsub("local%s+function", "")
    for fn in no_local:gmatch("function%s+([%w_]+[%.:]?[%w_.]*)%s*%(") do
        table.insert(global_funcs, fn)
    end

    local function dedupe_sort(list)
        local seen = {}
        for _, v in ipairs(list) do seen[v] = true end
        local out = {}
        for v in pairs(seen) do out[#out + 1] = v end
        table.sort(out)
        return out
    end

    return dedupe_sort(local_funcs), dedupe_sort(global_funcs), pcalls, line_count
end

local function add_lua_file(full, out, seen_files)
    if seen_files[full] then return end
    seen_files[full] = true
    local lf, gf, pc, lines = analyze_file(full)
    out[#out + 1] = {
        path = full,
        local_funcs = lf,
        global_funcs = gf,
        pcalls = pc,
        lines = lines,
    }
end

local function scan_dir(dir, out, seen_files, recursive)
    for file in lfs.dir(dir) do
        if file ~= "." and file ~= ".." then
            local full = dir .. "/" .. file
            local attr = lfs.attributes(full)
            if attr and attr.mode == "directory" and recursive then
                scan_dir(full, out, seen_files, true)
            elseif attr and attr.mode == "file" and file:match("%.lua$") then
                add_lua_file(full, out, seen_files)
            end
        end
    end
end

local files = {}
local seen_files = {}
if target_dir then
    scan_dir(target_dir, files, seen_files, true)
else
    scan_dir(project_dir .. "lua", files, seen_files, true)
    scan_dir(project_dir:gsub("/$", ""), files, seen_files, false)
end
table.sort(files, function(a, b) return a.path < b.path end)

local total_l, total_g, total_lines, total_pcalls = 0, 0, 0, 0
for _, e in ipairs(files) do
    if not summary_only then
        print("\n" .. c("bold", c("cyan", string.format("=== %s (%d lines) ===", e.path, e.lines))))
        print("  " .. c("green", "GLOBAL FUNCTIONS:"))
        if #e.global_funcs == 0 then
            print("    " .. c("dim", "(no global function)"))
        else
            for _, fn in ipairs(e.global_funcs) do
                print("    " .. c("cyan", "- " .. fn))
            end
        end
        print("  " .. c("yellow", "LOCAL FUNCTIONS:"))
        if #e.local_funcs == 0 then
            print("    " .. c("dim", "(no local function)"))
        else
            for _, fn in ipairs(e.local_funcs) do
                print("    " .. c("yellow", "- " .. fn))
            end
        end
    end
    total_l = total_l + #e.local_funcs
    total_g = total_g + #e.global_funcs
    total_lines = total_lines + e.lines
    total_pcalls = total_pcalls + #e.pcalls
end

-- Duplicated global functions across files
local dupes = {}
for _, e in ipairs(files) do
    for _, fn in ipairs(e.global_funcs) do
        dupes[fn] = dupes[fn] or {}
        dupes[fn][#dupes[fn] + 1] = e.path
    end
end
local dupe_names = {}
for fn, paths in pairs(dupes) do
    if #paths > 1 then
        dupe_names[#dupe_names + 1] = fn
    end
end
table.sort(dupe_names)

print("\n" .. c("bold", c("red", "DUPLICATED GLOBAL FUNCTIONS:")))
if #dupe_names == 0 then
    print("  " .. c("green", "(none)"))
else
    for _, fn in ipairs(dupe_names) do
        print("  " .. c("red", "- " .. fn) .. "  " .. c("dim", table.concat(dupes[fn], ", ")))
    end
end

print("\n" .. c("bold", c("red", "PCALL / XPCALL VIOLATIONS:")))
if total_pcalls == 0 then
    print("  " .. c("green", "(none)"))
else
    for _, e in ipairs(files) do
        for _, hit in ipairs(e.pcalls) do
            print("  " .. c("red", string.format("%s:%d", e.path, hit.line)) .. "  " .. c("dim", hit.text))
        end
    end
end

local by_lines = {}
for _, e in ipairs(files) do by_lines[#by_lines + 1] = e end
table.sort(by_lines, function(a, b)
    if a.lines ~= b.lines then return a.lines > b.lines end
    return a.path < b.path
end)

print("\n" .. c("bold", c("cyan", "FILES BY LINE COUNT:")))
for _, e in ipairs(by_lines) do
    print(string.format("  %5d  %s", e.lines, e.path))
end

-- Check required & optional Lua modules without pacman/apt or pcall
local LUA_DEPS = {
    { name = "lfs",         required = true,  desc = "LuaFileSystem" },
    { name = "dkjson",      required = true,  desc = "JSON parser" },
    { name = "lxp",         required = true,  desc = "LuaExpat (XML alerts)" },
    { name = "socket",      required = true,  desc = "LuaSocket (lyrics/tether)" },
    { name = "socket.unix", required = false, desc = "LuaSocket Unix (tether IPC)" },
    { name = "ssl.https",   required = true,  desc = "LuaSec HTTPS (lyrics_daemon)" },
    { name = "ltn12",       required = true,  desc = "LuaSocket LTN12" },
    { name = "lua-utf8",    required = false, desc = "luautf8 (optional; fallback: built-in utf8)" },
}

local CONKY_BINDINGS = {
    { name = "cairo",             so = "libcairo.so",             required = true },
    { name = "cairo_xlib",        so = "libcairo_xlib.so",        required = false },
    { name = "imlib2",            so = "libimlib2.so",            required = true },
    { name = "rsvg",              so = "librsvg.so",              required = true },
    { name = "cairo_text_helper", so = "libcairo_text_helper.so", required = false },
}

local EXTRA_LUA_PATH  = "/usr/share/lua/5.4/?.lua;/usr/share/lua/5.4/?/init.lua;/usr/local/share/lua/5.4/?.lua"
local EXTRA_LUA_CPATH = "/usr/lib/lua/5.4/?.so;/usr/local/lib/lua/5.4/?.so"

local function find_lua_module(name)
    local p = package.searchpath(name, package.path)
        or package.searchpath(name, package.cpath)
    if p then return p, _VERSION end
    local p54 = package.searchpath(name, EXTRA_LUA_PATH)
        or package.searchpath(name, EXTRA_LUA_CPATH)
    if p54 then return p54, "Lua 5.4" end
    return nil, nil
end

local function find_conky_binding(so_name)
    local dirs = { "/usr/lib/conky/", "/usr/local/lib/conky/", "/usr/lib64/conky/" }
    for _, d in ipairs(dirs) do
        local full = d .. so_name
        if lfs.attributes(full, "mode") == "file" then
            return full
        end
    end
    return nil
end

local missing_req = 0
print("\n" .. c("bold", c("cyan", "LUA DEPENDENCIES (" .. _VERSION .. "):")))
for _, dep in ipairs(LUA_DEPS) do
    local found, ver = find_lua_module(dep.name)
    if found then
        local tag = (ver == _VERSION) and "" or (" [" .. ver .. "]")
        print(string.format("  %s  %-14s %s%s",
            c("green", "OK     "), dep.name, c("dim", found .. tag), ""))
    elseif dep.required then
        missing_req = missing_req + 1
        print(string.format("  %s  %-14s %s",
            c("red", "MISSING"), dep.name, c("dim", dep.desc)))
    else
        print(string.format("  %s  %-14s %s",
            c("yellow", "OPT    "), dep.name, c("dim", dep.desc)))
    end
end

print("\n" .. c("bold", c("cyan", "CONKY LUA BINDINGS:")))
for _, b in ipairs(CONKY_BINDINGS) do
    local found = find_conky_binding(b.so)
    if found then
        print(string.format("  %s  %-18s %s", c("green", "OK     "), b.name, c("dim", found)))
    elseif b.required then
        missing_req = missing_req + 1
        print(string.format("  %s  %-18s %s", c("red", "MISSING"), b.name, c("dim", b.so)))
    else
        print(string.format("  %s  %-18s %s", c("yellow", "OPT    "), b.name, c("dim", b.so)))
    end
end

print("\n" .. c("bold", string.format(
    "%d files, %d lines, %d global, %d local functions, %d dupes, %d pcall violations, %d missing deps",
    #files, total_lines, total_g, total_l, #dupe_names, total_pcalls, missing_req
)))

if strict_check and (total_pcalls > 0 or missing_req > 0) then
    os.exit(1)
end
