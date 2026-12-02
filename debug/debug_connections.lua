#!/usr/bin/env lua
--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}

--[[[
debug/debug_connections.lua — standalone debug script for lua/hardware/connections.lua

Run from the project root:
  lua debug/debug_connections.lua
]]--

lfs = require("lfs")

local function get_root()
    local src = (debug.getinfo(1, "S").source or arg[0]):match("@(.*)") or arg[0] or "."
    local dir = src:match("^(.*[/\\])") or "./"
    local cwd = lfs.currentdir()
    if lfs.chdir(dir .. "..") then
        local r = lfs.currentdir()
        lfs.chdir(cwd)
        return r
    end
    return cwd
end

local root = get_root()
package.path = "./?.lua;" .. package.path .. ";"
    .. root .. "/lua/?.lua;"
    .. root .. "/lua/core/?.lua;"
    .. root .. "/lua/hardware/?.lua"

conky_parse = function(s) return s end
conky_window = { width = 340, height = 340 }
conky_log = function() end

script_dir = root .. "/"
JSON_PATH  = script_dir .. "tmp/"

require("hardware.connections")

local t0 = os.clock()

print("═══ ESTABLISHED (non-loopback) ═══")
local est = conky_net_connections({ state = "ESTABLISHED", include_udp = false, include_loopback = false })
print(string.format("Count: %d", #est))
for i, c in ipairs(est) do
    print(string.format("  %2d. %-16s pid=%-7s %-4s %s:%d -> %s:%d",
        i, c.app, tostring(c.pid), c.proto, c.local_ip, c.local_port, c.remote_ip, c.remote_port))
end

print("\n═══ SUMMARY BY APP (ESTABLISHED) ═══")
local sum = conky_net_connections_summary({ state = "ESTABLISHED" })
for _, s in ipairs(sum) do
    print(string.format("  %-18s pid=%-7s count=%d", s.app, tostring(s.pid), s.count))
end

print("\n═══ LISTEN (all TCP) ═══")
local lis = conky_net_connections({ state = "LISTEN", include_loopback = true })
print(string.format("Count: %d", #lis))
for i, c in ipairs(lis) do
    print(string.format("  %2d. %-16s pid=%-7s %-4s %s:%d",
        i, c.app, tostring(c.pid), c.proto, c.local_ip, c.local_port))
end

print("\n═══ CONKY ACCESSORS (first 5 ESTABLISHED) ═══")
print("conky_net_conn_count('ESTABLISHED') =", conky_net_conn_count("ESTABLISHED"))
for i = 1, math.min(5, conky_net_conn_count("ESTABLISHED")) do
    print(string.format("  [%d] %s", i, conky_net_conn_line(i, "ESTABLISHED")))
end

local elapsed_ms = (os.clock() - t0) * 1000
print(string.format("\nTotal elapsed: %.2f ms", elapsed_ms))
