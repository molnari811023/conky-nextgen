#!/usr/bin/env lua
--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}

--[[[
debug/debug_mmc.lua — standalone debug script for lua/hardware/mmc.lua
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
    .. root .. "/lua/hardware/?.lua"

require("hardware.mmc")

local t0 = os.clock()
local cards = conky_mmc_list()

print("═══ MMC / SD CARDS ═══")
print("Count:", #cards)
for i, c in ipairs(cards) do
    print(string.format("  [%d] dev=%s  name=%s  vendor=%s (%s)  type=%s  class=%s",
        i, c.dev, c.name, c.vendor, c.manfid, c.type,
        (c.speed_class ~= "" and c.speed_class or "-")))
    print(string.format("      size=%s  date=%s  serial=%s  mode=%s  in_flight=%d",
        c.size, c.date, c.serial, c.ro and "RO" or "RW", c.in_flight))
    if #c.mounts > 0 then
        for _, m in ipairs(c.mounts) do
            print(string.format("      mount: /dev/%s -> %s (%s)", m.part, m.mount, m.fstype))
        end
        print(string.format("      space: used=%s (%d%%)  free=%s (%d%%)",
            conky_mmc_used(i), conky_mmc_used_perc(i),
            conky_mmc_free(i), conky_mmc_free_perc(i)))
    else
        print("      mount: (unmounted)")
    end
end
print(string.format("\nTotal elapsed: %.3f ms", (os.clock() - t0) * 1000))
