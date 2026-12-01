--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[[[
lua/core/hot_reload.lua — Automatic SIGUSR1 reload when required Lua submodules change
]]--

--{{{
-- ## Hot Reload
--
-- Watches all project-local Lua modules loaded via `require()` (resolved via
-- `package.searchpath` + `lfs.attributes`) and sends `SIGUSR1` to the current
-- Conky process when any submodule's `mtime` changes on disk.
--
-- Disable with `_HOT_RELOAD = false` before `require("require")` if not wanted.
--}}}

local watched = {}
local initialized = false
local last_check_time = 0
local last_sig_time = 0

local function get_self_pid()
    local f = io.open("/proc/self/stat", "r")
    if not f then return nil end
    local pid = f:read("*n")
    f:close()
    return pid
end

local function is_project_lua(path)
    if not path or path == "" then return false end
    -- Skip system Lua libraries (/usr/lib/lua, /usr/share/lua)
    if path:match("^/usr/lib/") or path:match("^/usr/share/lua/") then
        return false
    end
    return true
end

function hot_reload_scan()
    if not lfs or not package.searchpath then return end
    for modname, loaded in pairs(package.loaded) do
        if loaded and type(modname) == "string" and not watched[modname] then
            local path = package.searchpath(modname, package.path)
            if path and is_project_lua(path) then
                local attr = lfs.attributes(path)
                if attr and attr.modification then
                    watched[modname] = {
                        path = path,
                        mtime = attr.modification,
                    }
                end
            end
        end
    end
    initialized = true
end

function hot_reload_check()
    if _HOT_RELOAD == false or not lfs then
        return false
    end

    if not initialized then
        hot_reload_scan()
        return false
    end

    local now = os.time()
    if (now - last_sig_time) < 1 or (now - last_check_time) < 1 then
        return false
    end
    last_check_time = now

    for modname, info in pairs(watched) do
        local attr = lfs.attributes(info.path)
        if attr and attr.modification and attr.modification ~= info.mtime then
            info.mtime = attr.modification
            last_sig_time = now
            package.loaded[modname] = nil
            local pid = get_self_pid()
            if pid then
                print(string.format("[hot_reload] %s changed -> SIGUSR1 PID %d", info.path, pid))
                os.execute("kill -USR1 " .. tostring(pid))
                return true
            end
        end
    end

    return false
end
