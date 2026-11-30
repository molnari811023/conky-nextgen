--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[=[
lua/iphone/core.lua — Shared helpers, USB discovery, lockdown/upower & JSON persistence for iPhone modules.
]=]

local M = {}

M.IPHONE_MODELS = {
	["iPhone8,1"] = "iPhone 6s",
	["iPhone8,2"] = "iPhone 6s Plus",
	["iPhone8,4"] = "iPhone SE (1st gen)",
	["iPhone9,1"] = "iPhone 7",
	["iPhone9,2"] = "iPhone 7 Plus",
	["iPhone9,3"] = "iPhone 7",
	["iPhone9,4"] = "iPhone 7 Plus",
	["iPhone10,1"] = "iPhone 8",
	["iPhone10,2"] = "iPhone 8 Plus",
	["iPhone10,3"] = "iPhone X",
	["iPhone10,4"] = "iPhone 8",
	["iPhone10,5"] = "iPhone 8 Plus",
	["iPhone10,6"] = "iPhone X",
	["iPhone11,2"] = "iPhone XS",
	["iPhone11,4"] = "iPhone XS Max",
	["iPhone11,6"] = "iPhone XS Max",
	["iPhone11,8"] = "iPhone XR",
	["iPhone12,1"] = "iPhone 11",
	["iPhone12,3"] = "iPhone 11 Pro",
	["iPhone12,5"] = "iPhone 11 Pro Max",
	["iPhone12,8"] = "iPhone SE (2nd gen)",
	["iPhone13,1"] = "iPhone 12 mini",
	["iPhone13,2"] = "iPhone 12",
	["iPhone13,3"] = "iPhone 12 Pro",
	["iPhone13,4"] = "iPhone 12 Pro Max",
	["iPhone14,2"] = "iPhone 13 Pro",
	["iPhone14,3"] = "iPhone 13 Pro Max",
	["iPhone14,4"] = "iPhone 13 mini",
	["iPhone14,5"] = "iPhone 13",
	["iPhone14,6"] = "iPhone SE (3rd gen)",
	["iPhone14,7"] = "iPhone 14",
	["iPhone14,8"] = "iPhone 14 Plus",
	["iPhone15,2"] = "iPhone 14 Pro",
	["iPhone15,3"] = "iPhone 14 Pro Max",
	["iPhone15,4"] = "iPhone 15",
	["iPhone15,5"] = "iPhone 15 Plus",
	["iPhone16,1"] = "iPhone 15 Pro",
	["iPhone16,2"] = "iPhone 15 Pro Max",
	["iPhone17,1"] = "iPhone 16 Pro",
	["iPhone17,2"] = "iPhone 16 Pro Max",
	["iPhone17,3"] = "iPhone 16",
	["iPhone17,4"] = "iPhone 16 Plus",
	["iPhone17,5"] = "iPhone 16e",
	["iPhone18,1"] = "iPhone 17 Pro",
	["iPhone18,2"] = "iPhone 17 Pro Max",
	["iPhone18,3"] = "iPhone 17",
	["iPhone18,4"] = "iPhone 17 Air",
}

local iphone_cache = {}

function M.cached_iphone(key, ok_ttl, retry_ttl, fn)
	local now = os.time()
	local e = iphone_cache[key]
	if e and now < e.expires then
		return e.value
	end
	local val, ok = fn()
	local ttl = ok and ok_ttl or (retry_ttl or 5)
	iphone_cache[key] = {
		expires = now + ttl,
		value = val,
	}
	return val
end

function M.run_idevice_cmd(cmd)
	if not lfs or lfs.attributes("/var/run/usbmuxd", "mode") == nil then
		return ""
	end
	local f = io.popen("timeout 3 " .. cmd .. " 2>/dev/null")
	if not f then
		return ""
	end
	local out = f:read("*a") or ""
	f:close()
	return out
end

function M.serial_to_udid(serial)
	if not serial or serial == "" then
		return ""
	end
	local p1, p2 = serial:match("^(%x%x%x%x%x%x%x%x)(%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x)$")
	if p1 and p2 then
		return p1 .. "-" .. p2
	end
	return serial
end

function M.split_bytes(b)
	local n = tonumber(b) or 0
	if n >= 1073741824 then
		return math.floor((n / 1073741824) * 100 + 0.5) / 100, "GiB"
	elseif n >= 1048576 then
		return math.floor((n / 1048576) * 10 + 0.5) / 10, "MiB"
	elseif n >= 1024 then
		return math.floor((n / 1024) * 10 + 0.5) / 10, "KiB"
	end
	return math.floor(n), "B"
end

function M.to_gb_num(b)
	local n = tonumber(b) or 0
	if n <= 0 then
		return 0
	end
	return math.floor((n / 100000000) + 0.5) / 10
end

function M.tr(key)
	if conky_get_tr then
		return conky_get_tr(key)
	end
	return key
end

------------------------------------------------------------
-- 1. USB Discovery & Connection State (Pure LFS, 2s cache)
------------------------------------------------------------

function conky_iphone_list()
	return cached("iphone_usb_list", 2, function()
		local list = {}
		if not lfs or lfs.attributes("/sys/bus/usb/devices", "mode") ~= "directory" then
			return list
		end
		for entry in lfs.dir("/sys/bus/usb/devices") do
			if entry ~= "." and entry ~= ".." and not entry:find(":") and not entry:match("^usb%d+$") then
				local base = "/sys/bus/usb/devices/" .. entry .. "/"
				local vendor = read_file(base .. "idVendor")
				if vendor == "05ac" then
					local product = read_file(base .. "product")
					local pid = read_file(base .. "idProduct")
					if (product and product:find("iPhone")) or (pid and pid:match("^12[9a]%x$")) then
						local serial = read_file(base .. "serial") or ""
						local busnum = read_num(base .. "busnum") or 0
						local devnum = read_num(base .. "devnum") or 0
						list[#list + 1] = {
							port = entry,
							usb_path = base,
							serial = serial,
							udid = M.serial_to_udid(serial),
							pid = pid or "",
							busnum = busnum,
							devnum = devnum,
						}
					end
				end
			end
		end
		table.sort(list, function(a, b)
			return a.port < b.port
		end)
		return list
	end)
end

function M.get_dev(i)
	local idx = tonumber(i) or 1
	return conky_iphone_list()[idx]
end

function conky_iphone_count()
	return #conky_iphone_list()
end

function get_iphone_usb_path(i)
	local dev = M.get_dev(i)
	return dev and dev.usb_path or nil
end

function conky_iphone_port(i)
	local dev = M.get_dev(i)
	return dev and dev.port or ""
end

function conky_iphone_serial_raw(i)
	local dev = M.get_dev(i)
	return dev and dev.serial or ""
end

function conky_iphone_udid(i)
	local dev = M.get_dev(i)
	if dev and dev.udid ~= "" then
		return dev.udid
	end
	if lfs and lfs.attributes("/var/lib/lockdown", "mode") == "directory" then
		local plist_udids = {}
		for entry in lfs.dir("/var/lib/lockdown") do
			local u = entry:match("^([%x%-]+)%.plist$")
			if u and u ~= "SystemConfiguration" then
				plist_udids[#plist_udids + 1] = u
			end
		end
		table.sort(plist_udids)
		local idx = tonumber(i) or 1
		if plist_udids[idx] then
			return plist_udids[idx]
		end
	end
	return ""
end

function iphone_is_connected(i)
	return M.get_dev(i) ~= nil
end

function conky_iphone_is_connected(i)
	return iphone_is_connected(i) and 1 or 0
end

function iphone_usb_connected(i)
	return M.get_dev(i) ~= nil
end

function conky_iphone_usb_connected(i)
	return iphone_usb_connected(i) and 1 or 0
end

------------------------------------------------------------
-- 2. Lockdown, UPower & JSON Persistence
------------------------------------------------------------

function M.get_lockdown_plist_data(udid)
	if not udid or udid == "" then
		return {}
	end
	return cached("iphone_lockdown_" .. udid, 300, function()
		local info = {}
		local path = "/var/lib/lockdown/" .. udid .. ".plist"
		local content = read_file(path)
		if content and content ~= "" then
			info.paired = true
			info.wifi_mac = content:match("<key>WiFiMACAddress</key>%s*<string>([^<]+)</string>")
			info.host_id = content:match("<key>HostID</key>%s*<string>([^<]+)</string>")
			info.system_buid = content:match("<key>SystemBUID</key>%s*<string>([^<]+)</string>")
		end
		if lfs and lfs.attributes("/var/lib/upower", "mode") == "directory" then
			for entry in lfs.dir("/var/lib/upower") do
				local name_part = entry:match("^history%-charge%-(.+)%-" .. udid:gsub("%-", "%%-") .. "%.dat$")
				if name_part then
					info.upower_name = name_part:gsub("_", " ")
					info.upower_usb_file = "/var/lib/upower/" .. entry
				end
			end
			if info.upower_name then
				local prefix = "history-charge-" .. info.upower_name:gsub(" ", "_") .. "-"
				for entry in lfs.dir("/var/lib/upower") do
					if starts_with(entry, prefix) then
						local mac = entry:match("([%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x])%.dat$")
						if mac then
							info.bt_mac = mac:upper()
							info.upower_bt_file = "/var/lib/upower/" .. entry
						end
					end
				end
			end
		end
		return info
	end)
end

function M.read_upower_last_charge(filepath)
	if not filepath then
		return nil, nil
	end
	local f = io.open(filepath, "r")
	if not f then
		return nil, nil
	end
	local last_line
	for line in f:lines() do
		if line ~= "" then
			last_line = line
		end
	end
	f:close()
	if not last_line then
		return nil, nil
	end
	local _, pct, state = last_line:match("^(%d+)%s+(%d+%.?%d*)%s+(%S+)")
	return tonumber(pct), state
end

function iphone_is_paired(i)
	local udid = conky_iphone_udid(i)
	if udid == "" then
		return false
	end
	return M.get_lockdown_plist_data(udid).paired == true
end

function conky_iphone_is_paired(i)
	return iphone_is_paired(i) and 1 or 0
end

local function get_persisted_path(udid)
	if not udid or udid == "" then
		return nil
	end
	local dir = (JSON_PATH and JSON_PATH ~= "") and JSON_PATH or ((os.getenv("HOME") or "/tmp") .. "/.conky/tmp/")
	return dir .. "iphone_" .. udid .. ".json"
end

function M.load_persisted_udid(udid)
	if not udid or udid == "" or not json then
		return {}
	end
	return cached("iphone_persist_" .. udid, 30, function()
		local p = get_persisted_path(udid)
		if not p then
			return {}
		end
		local raw = read_file(p)
		if not raw or raw == "" then
			return {}
		end
		local d = json.decode(raw)
		return type(d) == "table" and d or {}
	end)
end

function M.save_persisted_section(udid, section, tbl)
	if not udid or udid == "" or not json or type(tbl) ~= "table" then
		return
	end
	local p = get_persisted_path(udid)
	if not p then
		return
	end
	local data = M.load_persisted_udid(udid)
	data[section] = tbl
	local encoded = json.encode(data, { indent = true })
	if encoded then
		local f = io.open(p, "w")
		if f then
			f:write(encoded)
			f:close()
		end
	end
	if cache then
		cache["iphone_persist_" .. udid] = { time = os.time(), value = data }
	end
end

function M.parse_kv_output(raw)
	local t = {}
	local count = 0
	for line in (raw or ""):gmatch("[^\r\n]+") do
		local k, v = line:match("^%s*([%w_]+)%s*:%s*(.-)%s*$")
		if k and v and k ~= "ERROR" then
			t[k] = v
			count = count + 1
		end
	end
	return t, count > 0
end

return M
