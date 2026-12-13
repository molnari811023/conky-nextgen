--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[=[
lua/tether/core.lua — UNIX domain socket client, dual-TTL cache & raw tetherd queries.
]=]

local M = {}
local tether_cache = {}

local unix_socket
if package.searchpath and package.searchpath("socket.unix", package.cpath) then
	unix_socket = require("socket.unix")
end

local function cached_tether(key, ok_ttl, retry_ttl, fn)
	local now = os.time()
	local e = tether_cache[key]
	if e and now < e.expires then
		return e.value
	end
	local val, ok = fn()
	local ttl = ok and ok_ttl or (retry_ttl or 3)
	tether_cache[key] = {
		expires = now + ttl,
		value = val,
	}
	return val
end

function M.get_sock_path()
	if not lfs then
		return nil
	end
	local runtime = os.getenv("XDG_RUNTIME_DIR")
	if runtime and runtime ~= "" then
		local p = runtime .. "/tether/tetherd.sock"
		if lfs.attributes(p, "mode") == "socket" then
			return p
		end
	end
	local uid = lfs.attributes("/proc/self", "uid")
	if uid then
		local p = "/run/user/" .. tostring(uid) .. "/tether/tetherd.sock"
		if lfs.attributes(p, "mode") == "socket" then
			return p
		end
	end
	return nil
end

function M.query_json(cmd)
	local sock_path = M.get_sock_path()
	if not sock_path or not unix_socket or not json then
		return nil, false
	end
	local s = unix_socket()
	if not s then
		return nil, false
	end
	s:settimeout(1)
	local ok = s:connect(sock_path)
	if not ok then
		s:close()
		return nil, false
	end
	local sent = s:send('{"command":"' .. cmd .. '"}\n')
	if not sent then
		s:close()
		return nil, false
	end
	local line = s:receive("*l")
	s:close()
	if not line or line == "" then
		return nil, false
	end
	local data = json.decode(line)
	if type(data) ~= "table" then
		return nil, false
	end
	return data, true
end

function M.get_config()
	return cached("tether_bt_cfg", 60, function()
		local home = os.getenv("HOME") or ""
		if home == "" or not json then
			return {}
		end
		local bt_path = home .. "/.config/tether/bluetooth.json"
		local bt_raw = read_file(bt_path)
		if not bt_raw or bt_raw == "" then
			return {}
		end
		return decode_json_or_fail(bt_raw, bt_path)
	end)
end

function M.get_snapshot()
	return cached_tether("tether_snapshot", 5, 3, function()
		local d, ok = M.query_json("state_snapshot")
		return d or {}, ok
	end)
end

function M.get_bt_conn()
	return cached_tether("tether_bt_conn", 5, 3, function()
		local d, ok = M.query_json("bt_connection")
		return d or {}, ok
	end)
end

function M.get_airpods()
	return cached_tether("tether_airpods", 10, 5, function()
		local d, ok = M.query_json("bt_airpods")
		return d or {}, ok
	end)
end

function M.get_notifications()
	return cached_tether("tether_notifications", 5, 5, function()
		local d, ok = M.query_json("bt_list_notifications")
		return (d and type(d.notifications) == "table") and d.notifications or {}, ok
	end)
end

function M.get_threads()
	return cached_tether("tether_threads", 10, 5, function()
		local d, ok = M.query_json("bt_list_threads")
		return (d and type(d.threads) == "table") and d.threads or {}, ok
	end)
end

function M.get_calls()
	return cached_tether("tether_calls", 3, 3, function()
		local d, ok = M.query_json("bt_list_calls")
		return (d and type(d.calls) == "table") and d.calls or {}, ok
	end)
end

function M.get_call_history()
	return cached_tether("tether_call_history", 30, 10, function()
		local d, ok = M.query_json("bt_list_call_history")
		return (d and type(d.calls) == "table") and d.calls or {}, ok
	end)
end

function M.get_contacts()
	return cached_tether("tether_contacts", 60, 15, function()
		local d, ok = M.query_json("bt_list_contacts")
		return (d and type(d.contacts) == "table") and d.contacts or {}, ok
	end)
end

function M.get_bt_iphone_input()
	return cached("iphone_bt_input", 5, function()
		if not lfs or lfs.attributes("/sys/class/input", "mode") ~= "directory" then
			return nil
		end
		for entry in lfs.dir("/sys/class/input") do
			if entry:match("^input%d+$") then
				local base = "/sys/class/input/" .. entry .. "/"
				local bustype = read_file(base .. "id/bustype")
				local vendor = read_file(base .. "id/vendor")
				if bustype == "0005" and vendor and vendor:lower() == "004c" then
					local raw_name = read_file(base .. "name") or "iPhone"
					local clean_name = raw_name:gsub("%s*%(AVRCP%)%s*$", "")
					return {
						name = (clean_name ~= "" and clean_name or "iPhone"),
						raw_name = raw_name,
						phys = read_file(base .. "phys") or "",
						version = read_file(base .. "id/version") or "",
					}
				end
			end
		end
		return nil
	end)
end

return M
