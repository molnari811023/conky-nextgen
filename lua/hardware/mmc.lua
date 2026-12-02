--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[[[
lua/hardware/mmc.lua — SD/MMC card reader hardware telemetry, mount status,
and live I/O throughput via /sys/block/mmcblk* and /proc/mounts.
]]--
--{{{
-- ## MMC / SD Card Module
--
-- Pure Lua + lfs reader (zero external subprocesses). Detects inserted SD/MMC
-- cards on built-in PCIe/SDHCI readers (`mmcblk*`) even before mounting, and
-- resolves manufacturer, card standard (SDSC/SDHC/SDXC), speed class,
-- manufacturing date, write-protect switch state, mount points, and live
-- read/write MiB/s from `/sys/block/mmcblk*/stat`.
--
-- **Exposed/global functions:**
-- - `conky_mmc_list()`           — array of card tables (cached 2s)
-- - `conky_has_mmc()`            — 1 if any MMC/SD card is present, else 0
-- - `conky_mmc_count()`          — number of detected cards
-- - `conky_mmc_name(i)`          — card name (e.g. "APPSD")
-- - `conky_mmc_vendor(i)`        — decoded manufacturer (e.g. "PNY", "SanDisk")
-- - `conky_mmc_type(i)`          — card standard (e.g. "SDXC", "SDHC", "MMC")
-- - `conky_mmc_speed_class(i)`   — speed class string (e.g. "Class 10", "U3")
-- - `conky_mmc_date(i)`          — manufacturing date ("MM/YYYY")
-- - `conky_mmc_size(i)`          — formatted capacity (e.g. "58.2 GiB")
-- - `conky_mmc_ro(i)`            — "RO" if write-protected, else "RW"
-- - `conky_mmc_mount(i)`         — first mount point (or "")
-- - `conky_mmc_fstype(i)`        — filesystem type of first mount (or "")
-- - `conky_mmc_free(i)`          — free space on first mount (e.g. "28.0 GiB")
-- - `conky_mmc_used(i)`          — used space on first mount (e.g. "30.9 GiB")
-- - `conky_mmc_free_perc(i)`     — free space percentage (0..100)
-- - `conky_mmc_used_perc(i)`     — used space percentage (0..100)
-- - `conky_mmc_read_mbps(i)`     — live read speed in MiB/s
-- - `conky_mmc_write_mbps(i)`    — live write speed in MiB/s
-- - `conky_mmc_busy(i)`          — 1 if I/O is currently in flight, else 0
--}}}

local lfs = lfs or require("lfs")

local MANFID_NAMES = {
    ["0x000001"] = "Panasonic",
    ["0x000002"] = "Toshiba/Kioxia",
    ["0x000003"] = "SanDisk",
    ["0x000011"] = "Toshiba",
    ["0x000013"] = "Micron",
    ["0x000015"] = "Samsung",
    ["0x00001b"] = "Samsung",
    ["0x000027"] = "Phison",
    ["0x000028"] = "Lexar",
    ["0x000041"] = "Kingston",
    ["0x000045"] = "TeamGroup",
    ["0x000056"] = "PNY",
    ["0x00006f"] = "STMicro",
    ["0x000074"] = "Transcend",
    ["0x000076"] = "Patriot",
    ["0x000082"] = "Sony",
    ["0x000089"] = "Silicon Power",
    ["0x000090"] = "SK Hynix",
    ["0x00009c"] = "Sony",
    ["0x0000ad"] = "Longsys",
    ["0x0000fe"] = "Micron",
}

local SPEED_CLASS_MAP = {
    [0x00] = "Class 0",
    [0x01] = "Class 2",
    [0x02] = "Class 4",
    [0x03] = "Class 6",
    [0x04] = "Class 10",
}

local _io_prev = {}
local _mmc_cache = { time = 0, data = {} }

local function trim(s)
    local res = (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
    return res
end

local function read_sys(path)
    local f = io.open(path, "r")
    if not f then return "" end
    local s = f:read("*a")
    f:close()
    return trim(s)
end

local function unescape_mount_path(s)
    return (s:gsub("\\(%d%d%d)", function(oct)
        local n = tonumber(oct, 8)
        return n and string.char(n) or oct
    end))
end

local function format_bytes(bytes)
    if bytes <= 0 then return "0 B" end
    local units = { "B", "KiB", "MiB", "GiB", "TiB" }
    local idx = 1
    local val = bytes
    while val >= 1024 and idx < #units do
        val = val / 1024
        idx = idx + 1
    end
    return string.format("%.1f %s", val, units[idx])
end

local function decode_sd_standard(base_type, size_bytes, csd_hex)
    if base_type ~= "SD" then return base_type ~= "" and base_type or "MMC" end
    local csd0 = tonumber((csd_hex or ""):sub(1, 2), 16)
    if not csd0 then return "SD" end
    local csd_struct = math.floor(csd0 / 64)
    if csd_struct == 0 then
        return "SDSC"
    elseif csd_struct == 1 then
        if size_bytes > (32 * 1024 * 1024 * 1024) then
            return "SDXC"
        end
        return "SDHC"
    elseif csd_struct >= 2 then
        return "SDUC"
    end
    return "SD"
end

local function decode_speed_class(ssr_hex)
    if not ssr_hex or #ssr_hex < 32 then return "" end
    local parts = {}
    local sc_byte = tonumber(ssr_hex:sub(17, 18), 16)
    if sc_byte and SPEED_CLASS_MAP[sc_byte] and sc_byte > 0 then
        parts[#parts + 1] = SPEED_CLASS_MAP[sc_byte]
    end
    local uhs_byte = tonumber(ssr_hex:sub(29, 30), 16)
    if uhs_byte then
        local uhs = math.floor(uhs_byte / 16)
        if uhs == 1 then
            parts[#parts + 1] = "U1"
        elseif uhs == 3 then
            parts[#parts + 1] = "U3"
        end
    end
    local vsc = tonumber(ssr_hex:sub(31, 32), 16)
    if vsc == 6 or vsc == 10 or vsc == 30 or vsc == 60 or vsc == 90 then
        parts[#parts + 1] = "V" .. tostring(vsc)
    end
    return table.concat(parts, " / ")
end

local function read_mounts_by_dev()
    local mounts = {}
    local f = io.open("/proc/mounts", "r")
    if not f then return mounts end
    for line in f:lines() do
        local dev, raw_mount, fstype = line:match("^/dev/(mmcblk%S+)%s+(%S+)%s+(%S+)")
        if dev and raw_mount then
            local base = dev:match("^(mmcblk%d+)")
            if base then
                mounts[base] = mounts[base] or {}
                mounts[base][#mounts[base] + 1] = {
                    part = dev,
                    mount = unescape_mount_path(raw_mount),
                    fstype = fstype or "",
                }
            end
        end
    end
    f:close()
    return mounts
end

local function read_io_rates(blk_name, stat_str)
    -- /sys/block/<dev>/stat fields:
    -- 1:reads_ok 2:reads_merged 3:sectors_read 4:ms_read
    -- 5:writes_ok 6:writes_merged 7:sectors_written 8:ms_write 9:in_flight
    local nums = {}
    for w in (stat_str or ""):gmatch("%S+") do
        nums[#nums + 1] = tonumber(w) or 0
    end
    local sec_r = nums[3] or 0
    local sec_w = nums[7] or 0
    local in_flight = nums[9] or 0
    local now = os.time()

    local prev = _io_prev[blk_name]
    local read_mbps, write_mbps = 0.0, 0.0
    if prev and now > prev.time then
        local dt = now - prev.time
        local dr = math.max(0, sec_r - prev.sec_r) * 512 / (1024 * 1024) / dt
        local dw = math.max(0, sec_w - prev.sec_w) * 512 / (1024 * 1024) / dt
        read_mbps = dr
        write_mbps = dw
    end
    _io_prev[blk_name] = { time = now, sec_r = sec_r, sec_w = sec_w }
    return read_mbps, write_mbps, in_flight
end

function conky_mmc_list()
    local now = os.time()
    if (now - _mmc_cache.time) < 2 and _mmc_cache.data then
        return _mmc_cache.data
    end

    local result = {}
    if not lfs then return result end

    local mounts_by_dev = read_mounts_by_dev()
    local blocks = {}
    local ok, iter, dir_obj = pcall(lfs.dir, "/sys/block")
    if ok then
        for entry in iter, dir_obj do
            if entry:match("^mmcblk%d+$") then
                blocks[#blocks + 1] = entry
            end
        end
    end
    table.sort(blocks)

    for _, blk in ipairs(blocks) do
        local bdir = "/sys/block/" .. blk
        local ddir = bdir .. "/device"
        local sectors = tonumber(read_sys(bdir .. "/size")) or 0
        local size_bytes = sectors * 512
        local ro = (tonumber(read_sys(bdir .. "/ro")) or 0) == 1
        local name = read_sys(ddir .. "/name")
        local base_type = read_sys(ddir .. "/type")
        local manfid = read_sys(ddir .. "/manfid"):lower()
        local oemid = read_sys(ddir .. "/oemid")
        local serial = read_sys(ddir .. "/serial")
        local mdate = read_sys(ddir .. "/date")
        local csd = read_sys(ddir .. "/csd")
        local ssr = read_sys(ddir .. "/ssr")
        local stat_str = read_sys(bdir .. "/stat")
        local read_mbps, write_mbps, in_flight = read_io_rates(blk, stat_str)

        local mlist = mounts_by_dev[blk] or {}
        local first_mount = mlist[1] and mlist[1].mount or ""
        local first_fs = mlist[1] and mlist[1].fstype or ""

        result[#result + 1] = {
            dev = blk,
            name = (name ~= "" and name) or blk,
            vendor = MANFID_NAMES[manfid] or manfid,
            manfid = manfid,
            oemid = oemid,
            serial = serial,
            date = mdate,
            type = decode_sd_standard(base_type, size_bytes, csd),
            speed_class = decode_speed_class(ssr),
            size_bytes = size_bytes,
            size = format_bytes(size_bytes),
            ro = ro,
            mounts = mlist,
            mount = first_mount,
            fstype = first_fs,
            read_mbps = read_mbps,
            write_mbps = write_mbps,
            in_flight = in_flight,
        }
    end

    _mmc_cache.time = now
    _mmc_cache.data = result
    return result
end

local function mmc_at(i)
    local list = conky_mmc_list()
    return list[tonumber(i) or 1]
end

function conky_has_mmc()
    return (#conky_mmc_list() > 0) and 1 or 0
end

function conky_mmc_count()
    return #conky_mmc_list()
end

function conky_mmc_name(i)
    local d = mmc_at(i)
    return d and d.name or ""
end

function conky_mmc_vendor(i)
    local d = mmc_at(i)
    return d and d.vendor or ""
end

function conky_mmc_type(i)
    local d = mmc_at(i)
    return d and d.type or ""
end

function conky_mmc_speed_class(i)
    local d = mmc_at(i)
    return d and d.speed_class or ""
end

function conky_mmc_date(i)
    local d = mmc_at(i)
    return d and d.date or ""
end

function conky_mmc_size(i)
    local d = mmc_at(i)
    return d and d.size or ""
end

function conky_mmc_ro(i)
    local d = mmc_at(i)
    if not d then return "" end
    return d.ro and "RO" or "RW"
end

function conky_mmc_mount(i)
    local d = mmc_at(i)
    return d and d.mount or ""
end

function conky_mmc_fstype(i)
    local d = mmc_at(i)
    return d and d.fstype or ""
end

local function read_mount_space(mount)
    if not mount or mount == "" then return nil end
    -- Inside Conky, prefer native statvfs via conky_parse (zero subprocesses)
    if type(conky_parse) == "function" and conky_window then
        local free_s = conky_parse("${fs_free " .. mount .. "}")
        local used_s = conky_parse("${fs_used " .. mount .. "}")
        local up_s = conky_parse("${fs_used_perc " .. mount .. "}")
        local fp_s = conky_parse("${fs_free_perc " .. mount .. "}")
        if free_s and not free_s:find("${fs_free", 1, true) then
            return {
                free = free_s,
                used = used_s,
                used_perc = tonumber(up_s) or 0,
                free_perc = tonumber(fp_s) or 0,
            }
        end
    end
    -- Standalone Lua fallback (cached per 2s via conky_mmc_list TTL)
    local p = io.popen(string.format("df -B1 -P '%s' 2>/dev/null | tail -n 1", mount:gsub("'", "'\\''")))
    if not p then return nil end
    local line = p:read("*l")
    p:close()
    if not line then return nil end
    local total, used, avail = line:match("^%S+%s+(%d+)%s+(%d+)%s+(%d+)")
    total, used, avail = tonumber(total), tonumber(used), tonumber(avail)
    if not total or total <= 0 then return nil end
    local used_perc = math.floor((used / total) * 100 + 0.5)
    local free_perc = math.max(0, 100 - used_perc)
    return {
        free = format_bytes(avail),
        used = format_bytes(used),
        used_perc = used_perc,
        free_perc = free_perc,
    }
end

local function mmc_space_at(i)
    local d = mmc_at(i)
    if not d or d.mount == "" then return nil end
    if not d._space then
        d._space = read_mount_space(d.mount)
    end
    return d._space
end

function conky_mmc_free(i)
    local s = mmc_space_at(i)
    return s and s.free or ""
end

function conky_mmc_used(i)
    local s = mmc_space_at(i)
    return s and s.used or ""
end

function conky_mmc_free_perc(i)
    local s = mmc_space_at(i)
    return s and s.free_perc or 0
end

function conky_mmc_used_perc(i)
    local s = mmc_space_at(i)
    return s and s.used_perc or 0
end

function conky_mmc_read_mbps(i)
    local d = mmc_at(i)
    return d and string.format("%.1f", d.read_mbps) or "0.0"
end

function conky_mmc_write_mbps(i)
    local d = mmc_at(i)
    return d and string.format("%.1f", d.write_mbps) or "0.0"
end

function conky_mmc_busy(i)
    local d = mmc_at(i)
    return (d and d.in_flight > 0) and 1 or 0
end
