--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}

--{{{
-- hardware/connections.lua — Active network connections + owning application
-- Pure Lua + lfs reader over /proc/net/{tcp,tcp6,udp,udp6} and /proc/<pid>/fd.
-- Zero external subprocesses; results are cached for TTL seconds (default 2s).
--
-- Exposed functions:
--   conky_net_connections(opts)         -> array of connection records
--     opts: { state = "ESTABLISHED"|"LISTEN"|"ALL", include_udp = false,
--             include_loopback = false, ttl = 2 }
--   conky_net_connections_summary(opts) -> array grouped by { app, pid, count, ... }
--   conky_net_conn_count(state_filter)  -> integer
--   conky_net_conn_app(index, state_filter)    -> string
--   conky_net_conn_pid(index, state_filter)    -> string
--   conky_net_conn_proto(index, state_filter)  -> string
--   conky_net_conn_state(index, state_filter)  -> string
--   conky_net_conn_local(index, state_filter)  -> string ("ip:port")
--   conky_net_conn_remote(index, state_filter) -> string ("ip:port")
--   conky_net_conn_line(index, state_filter)   -> string ("app  remote_ip:port")
--   conky_net_conn_clear_cache()
--}}}

local lfs = lfs or require("lfs")

local DEFAULT_TTL = 2

local TCP_STATES = {
    ["01"] = "ESTABLISHED",
    ["02"] = "SYN_SENT",
    ["03"] = "SYN_RECV",
    ["04"] = "FIN_WAIT1",
    ["05"] = "FIN_WAIT2",
    ["06"] = "TIME_WAIT",
    ["07"] = "CLOSE",
    ["08"] = "CLOSE_WAIT",
    ["09"] = "LAST_ACK",
    ["0A"] = "LISTEN",
    ["0B"] = "CLOSING",
    ["0C"] = "NEW_SYN_RECV",
}

local _cache = {
    time = 0,
    ttl = DEFAULT_TTL,
    gen = 0,
    raw = nil,
    filtered = {},
}

local _uid_names = nil

local function uid_to_name(uid)
    if uid == 0 then return "root/system" end
    if not _uid_names then
        _uid_names = {}
        local f = io.open("/etc/passwd", "r")
        if f then
            for line in f:lines() do
                local name, id = line:match("^([^:]+):[^:]*:(%d+):")
                if name and id then
                    _uid_names[tonumber(id)] = name
                end
            end
            f:close()
        end
    end
    return _uid_names[uid] or ("uid:" .. tostring(uid))
end

local function read_first_line(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local line = f:read("*l")
    f:close()
    return line
end

local function decode_ipv4(hex)
    if not hex or #hex ~= 8 then return hex or "?" end
    local b4 = tonumber(hex:sub(1, 2), 16) or 0
    local b3 = tonumber(hex:sub(3, 4), 16) or 0
    local b2 = tonumber(hex:sub(5, 6), 16) or 0
    local b1 = tonumber(hex:sub(7, 8), 16) or 0
    return string.format("%d.%d.%d.%d", b1, b2, b3, b4)
end

local function decode_ipv6(hex)
    if not hex or #hex ~= 32 then return hex or "?" end
    -- Linux /proc/net/tcp6 stores 4x32-bit words in host (little-endian) order
    local bytes = {}
    for w = 0, 3 do
        local off = w * 8
        for b = 3, 0, -1 do
            local pos = off + b * 2 + 1
            bytes[#bytes + 1] = hex:sub(pos, pos + 1):lower()
        end
    end
    local full = table.concat(bytes)
    if full == "00000000000000000000000000000000" then
        return "::"
    elseif full == "00000000000000000000000000000001" then
        return "::1"
    elseif full:sub(1, 24) == "00000000000000000000ffff" then
        -- IPv4-mapped IPv6 (::ffff:a.b.c.d)
        local a = tonumber(full:sub(25, 26), 16) or 0
        local b = tonumber(full:sub(27, 28), 16) or 0
        local c = tonumber(full:sub(29, 30), 16) or 0
        local d = tonumber(full:sub(31, 32), 16) or 0
        return string.format("%d.%d.%d.%d", a, b, c, d)
    end
    local groups = {}
    for g = 1, 32, 4 do
        local part = full:sub(g, g + 3):gsub("^0+", "")
        if part == "" then part = "0" end
        groups[#groups + 1] = part
    end
    return table.concat(groups, ":")
end

local function decode_addr(hex_addr, is_v6)
    local ip_hex, port_hex = hex_addr:match("^([^:]+):([^:]+)$")
    if not ip_hex then return "?", 0 end
    local ip = is_v6 and decode_ipv6(ip_hex) or decode_ipv4(ip_hex)
    local port = tonumber(port_hex, 16) or 0
    return ip, port
end

local function is_loopback_ip(ip)
    return ip == "127.0.0.1" or ip == "::1" or ip:sub(1, 4) == "127."
end

local function parse_proc_net(path, proto, is_v6, out, wanted_inodes)
    local f = io.open(path, "r")
    if not f then return end
    local first = true
    for line in f:lines() do
        if first then
            first = false
        else
            -- Fields: sl local_address rem_address st tx_queue:rx_queue tr:tm->when retrnsmt uid timeout inode ...
            local laddr, raddr, st, uid, inode = line:match(
                "^%s*%d+:%s+(%S+)%s+(%S+)%s+(%S+)%s+%S+%s+%S+%s+%S+%s+(%d+)%s+%d+%s+(%d+)"
            )
            if laddr and inode and inode ~= "0" then
                local lip, lport = decode_addr(laddr, is_v6)
                local rip, rport = decode_addr(raddr, is_v6)
                local state = TCP_STATES[st:upper()] or st
                -- In UDP, st=07 is unconnected/listen-like, st=01 is connected
                if proto:sub(1, 3) == "udp" then
                    state = (st == "01") and "ESTABLISHED" or "UNCONN"
                end
                wanted_inodes[inode] = true
                out[#out + 1] = {
                    proto = proto,
                    is_v6 = is_v6,
                    state = state,
                    local_ip = lip,
                    local_port = lport,
                    remote_ip = rip,
                    remote_port = rport,
                    uid = tonumber(uid) or 0,
                    inode = inode,
                    pid = nil,
                    app = nil,
                }
            end
        end
    end
    f:close()
end

local function resolve_inode_owners(wanted_inodes)
    local owners = {}
    if not next(wanted_inodes) then return owners end
    local my_uid = lfs.attributes("/proc/self", "uid")

    for entry in lfs.dir("/proc") do
        if entry:match("^%d+$") then
            local pdir = "/proc/" .. entry
            local fd_dir = pdir .. "/fd"
            local fd_attr = lfs.attributes(fd_dir)
            if fd_attr and fd_attr.mode == "directory"
                and (not my_uid or fd_attr.uid == my_uid)
                and (fd_attr.permissions or ""):sub(1, 1) == "r" then
                local pid = tonumber(entry)
                local comm = nil
                for fd in lfs.dir(fd_dir) do
                    if fd ~= "." and fd ~= ".." then
                        local target = lfs.symlinkattributes(fd_dir .. "/" .. fd, "target")
                        if target then
                            local inode = target:match("^socket:%[(%d+)%]$")
                            if inode and wanted_inodes[inode] and not owners[inode] then
                                if not comm then
                                    comm = read_first_line(pdir .. "/comm") or ("pid:" .. entry)
                                end
                                owners[inode] = { pid = pid, app = comm }
                            end
                        end
                    end
                end
            end
        end
    end

    return owners
end

local function load_all_connections(ttl)
    local now = os.time()
    local effective_ttl = ttl or _cache.ttl or DEFAULT_TTL
    if _cache.raw and (now - _cache.time) < effective_ttl then
        return _cache.raw
    end

    local rows = {}
    local wanted_inodes = {}
    parse_proc_net("/proc/net/tcp", "tcp", false, rows, wanted_inodes)
    parse_proc_net("/proc/net/tcp6", "tcp6", true, rows, wanted_inodes)
    parse_proc_net("/proc/net/udp", "udp", false, rows, wanted_inodes)
    parse_proc_net("/proc/net/udp6", "udp6", true, rows, wanted_inodes)

    local owners = resolve_inode_owners(wanted_inodes)
    for _, row in ipairs(rows) do
        local owner = owners[row.inode]
        if owner then
            row.pid = owner.pid
            row.app = owner.app
        else
            row.pid = 0
            row.app = uid_to_name(row.uid)
        end
    end

    _cache.raw = rows
    _cache.time = now
    _cache.gen = _cache.gen + 1
    _cache.filtered = {}
    return rows
end

local function format_endpoint(ip, port)
    if ip:find(":", 1, true) then
        return string.format("[%s]:%d", ip, port)
    end
    return string.format("%s:%d", ip, port)
end

function conky_net_conn_clear_cache()
    _cache.raw = nil
    _cache.time = 0
    _cache.filtered = {}
end

function conky_net_connections(opts)
    opts = opts or {}
    local state_filter = (opts.state or "ESTABLISHED"):upper()
    local include_udp = opts.include_udp == true
    local include_loopback = opts.include_loopback == true
    local raw = load_all_connections(opts.ttl)

    local cache_key = state_filter .. "|" .. tostring(include_udp) .. "|" .. tostring(include_loopback)
    local cached = _cache.filtered[cache_key]
    if cached then
        return cached
    end

    local out = {}
    for _, row in ipairs(raw) do
        local proto_ok = include_udp or (row.proto:sub(1, 3) == "tcp")
        local state_ok = (state_filter == "ALL") or (row.state == state_filter)
        local lo_ok = include_loopback or (not is_loopback_ip(row.remote_ip) and not is_loopback_ip(row.local_ip))
        if proto_ok and state_ok and lo_ok then
            out[#out + 1] = row
        end
    end

    table.sort(out, function(a, b)
        if a.app ~= b.app then return a.app < b.app end
        if a.remote_ip ~= b.remote_ip then return a.remote_ip < b.remote_ip end
        return a.remote_port < b.remote_port
    end)

    _cache.filtered[cache_key] = out
    return out
end

function conky_net_connections_summary(opts)
    local conns = conky_net_connections(opts)
    local by_app = {}
    local order = {}

    for _, c in ipairs(conns) do
        local key = c.app .. "#" .. tostring(c.pid)
        local rec = by_app[key]
        if not rec then
            rec = {
                app = c.app,
                pid = c.pid,
                count = 0,
                established = 0,
                listen = 0,
                remotes = {},
            }
            by_app[key] = rec
            order[#order + 1] = rec
        end
        rec.count = rec.count + 1
        if c.state == "ESTABLISHED" then
            rec.established = rec.established + 1
        elseif c.state == "LISTEN" then
            rec.listen = rec.listen + 1
        end
        if c.remote_port > 0 then
            rec.remotes[#rec.remotes + 1] = format_endpoint(c.remote_ip, c.remote_port)
        end
    end

    table.sort(order, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.app < b.app
    end)

    return order
end

local function get_conn_at(index, state_filter)
    local i = tonumber(index) or 1
    local conns = conky_net_connections({ state = state_filter or "ESTABLISHED" })
    return conns[i]
end

function conky_net_conn_count(state_filter)
    local conns = conky_net_connections({ state = state_filter or "ESTABLISHED" })
    return #conns
end

function conky_net_conn_app(index, state_filter)
    local c = get_conn_at(index, state_filter)
    return c and c.app or ""
end

function conky_net_conn_pid(index, state_filter)
    local c = get_conn_at(index, state_filter)
    return (c and c.pid and c.pid > 0) and tostring(c.pid) or "-"
end

function conky_net_conn_proto(index, state_filter)
    local c = get_conn_at(index, state_filter)
    return c and c.proto or ""
end

function conky_net_conn_state(index, state_filter)
    local c = get_conn_at(index, state_filter)
    return c and c.state or ""
end

function conky_net_conn_local(index, state_filter)
    local c = get_conn_at(index, state_filter)
    return c and format_endpoint(c.local_ip, c.local_port) or ""
end

function conky_net_conn_remote(index, state_filter)
    local c = get_conn_at(index, state_filter)
    return c and format_endpoint(c.remote_ip, c.remote_port) or ""
end

function conky_net_conn_line(index, state_filter)
    local c = get_conn_at(index, state_filter)
    if not c then return "" end
    local ep = (c.state == "LISTEN")
        and format_endpoint(c.local_ip, c.local_port)
        or format_endpoint(c.remote_ip, c.remote_port)
    return string.format("%-16s %s", c.app:sub(1, 16), ep)
end
