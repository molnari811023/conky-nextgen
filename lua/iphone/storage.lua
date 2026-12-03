--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[=[
lua/iphone/storage.lua — Disk usage, installed apps count, App Documents Storage, DCIM & Music (rustunes) accessors.
]=]

local C = require("iphone.core")

------------------------------------------------------------
-- Storage / Disk Usage & Installed Apps
------------------------------------------------------------

local function get_idevice_disk(i)
	local dev = C.get_dev(i)
	local udid = (dev and dev.udid ~= "") and dev.udid or conky_iphone_udid(i)
	if not dev or dev.udid == "" then
		return C.load_persisted_udid(udid).disk or {}
	end
	return C.cached_iphone("iphone_disk_" .. dev.udid, 60, 5, function()
		local out = C.run_idevice_cmd("ideviceinfo -u " .. dev.udid .. " -q com.apple.disk_usage")
		local t, ok = C.parse_kv_output(out)
		if ok then
			C.save_persisted_section(dev.udid, "disk", t)
			return t, true
		end
		return C.load_persisted_udid(dev.udid).disk or {}, false
	end)
end

local function get_disk_numbers(i)
	local d = get_idevice_disk(i)
	local total = tonumber(d.TotalDiskCapacity) or tonumber(d.TotalDataCapacity) or 0
	local data_total = tonumber(d.TotalDataCapacity) or total
	local data_avail = tonumber(d.TotalDataAvailable) or tonumber(d.AmountDataAvailable) or 0
	local used = (total > 0 and data_avail > 0 and total >= data_avail) and (total - data_avail)
		or ((data_total > 0 and data_total >= data_avail) and (data_total - data_avail) or 0)
	local perc = (total > 0) and math.min(100, math.max(0, math.floor((used / total) * 100 + 0.5))) or 0
	return total, used, data_avail, perc
end

function conky_iphone_storage_total_gb(i)
	local total = get_disk_numbers(i)
	return string.format("%.1f GB", C.to_gb_num(total))
end

function conky_iphone_storage_used_gb(i)
	local _, used = get_disk_numbers(i)
	return string.format("%.1f GB", C.to_gb_num(used))
end

function conky_iphone_storage_free_gb(i)
	local _, _, free = get_disk_numbers(i)
	return string.format("%.1f GB", C.to_gb_num(free))
end

function conky_iphone_storage_perc(i)
	local _, _, _, perc = get_disk_numbers(i)
	return perc
end

function conky_iphone_apps_count(i)
	local dev = C.get_dev(i)
	local udid = (dev and dev.udid ~= "") and dev.udid or conky_iphone_udid(i)
	if not dev or dev.udid == "" then
		local p = C.load_persisted_udid(udid).apps
		return (type(p) == "table" and tonumber(p.count)) or 0
	end
	return C.cached_iphone("iphone_apps_count_" .. dev.udid, 300, 15, function()
		local out = C.run_idevice_cmd("ideviceinstaller -u " .. dev.udid .. " -l")
		if out == "" or out:find("unrecognized option") then
			out = C.run_idevice_cmd("ideviceinstaller -u " .. dev.udid .. " list --user")
		end
		if out == "" or out:find("^ERROR:") or out:find("Could not connect") then
			local p = C.load_persisted_udid(dev.udid).apps
			return (type(p) == "table" and tonumber(p.count)) or 0, false
		end
		local count = 0
		for line in out:gmatch("[^\r\n]+") do
			if not line:match("^Total:") and not line:match("^CFBundleIdentifier") and line:find(",") then
				count = count + 1
			end
		end
		if count > 0 then
			C.save_persisted_section(dev.udid, "apps", { count = count })
		end
		return count, count > 0
	end)
end

------------------------------------------------------------
-- App Documents Storage, DCIM & Music (Non-blocking JSON + Async Fetch)
------------------------------------------------------------

local iphone_apps_cache = { mtime = -1, last_check = 0, data = nil }
local last_iphone_apps_trigger = 0

local function get_iphone_apps_json_path()
	local dir = (JSON_PATH and JSON_PATH ~= "") and JSON_PATH or ((os.getenv("HOME") or "/tmp") .. "/.conky/tmp/")
	return dir .. "iphone_apps.json"
end

local function load_iphone_apps_data()
	local now = os.time()
	if iphone_apps_cache.data and (now - iphone_apps_cache.last_check) < 2 then
		return iphone_apps_cache.data
	end
	iphone_apps_cache.last_check = now
	local path = get_iphone_apps_json_path()
	if not lfs or not json then
		return iphone_apps_cache.data or {}
	end
	local attr = lfs.attributes(path)
	if not attr or attr.mode ~= "file" then
		iphone_apps_cache.mtime = -1
		iphone_apps_cache.data = {}
		return iphone_apps_cache.data
	end
	if attr.modification ~= iphone_apps_cache.mtime then
		local content = read_file(path)
		if content and content ~= "" then
			local decoded = json.decode(content)
			if type(decoded) == "table" then
				iphone_apps_cache.mtime = attr.modification
				iphone_apps_cache.data = decoded
			end
		end
	end
	return iphone_apps_cache.data or {}
end

function conky_iphone_apps_update(interval, i)
	local dev = C.get_dev(i)
	if not dev or dev.udid == "" then
		return ""
	end
	local now = os.time()
	local iv = tonumber(interval) or 60
	if now - last_iphone_apps_trigger < iv then
		return ""
	end
	last_iphone_apps_trigger = now
	local root = (script_dir and script_dir ~= "") and script_dir or ((os.getenv("HOME") or "/tmp") .. "/.conky/")
	local script = root .. "sh/fetch_iphone_apps.sh"
	if lfs and lfs.attributes(script, "mode") == "file" then
		os.execute("/usr/bin/bash '" .. script .. "' '" .. dev.udid .. "' >/dev/null 2>&1 &")
	end
	return ""
end

function conky_iphone_app_storage_list(i)
	local dev = C.get_dev(i)
	if not dev or dev.udid == "" then
		return {}
	end
	local data = load_iphone_apps_data()
	if data.udid and data.udid ~= "" and data.udid ~= dev.udid then
		return {}
	end
	return (type(data.apps) == "table") and data.apps or {}
end

function conky_iphone_app_storage_count(i)
	return #conky_iphone_app_storage_list(i)
end

function conky_iphone_app_storage_entry(idx, i)
	local list = conky_iphone_app_storage_list(i)
	return list[tonumber(idx) or 1]
end

function conky_iphone_app_storage_name(idx, i)
	local e = conky_iphone_app_storage_entry(idx, i)
	return (e and e.name) or ""
end

function conky_iphone_app_storage_bundle(idx, i)
	local e = conky_iphone_app_storage_entry(idx, i)
	return (e and e.bundle_id) or ""
end

function conky_iphone_app_storage_path(idx, i)
	local e = conky_iphone_app_storage_entry(idx, i)
	return (e and e.path) or ""
end

function conky_iphone_app_storage_icon(idx, i)
	local e = conky_iphone_app_storage_entry(idx, i)
	return (e and e.icon) or ""
end

function conky_iphone_app_storage_bytes(idx, i)
	local e = conky_iphone_app_storage_entry(idx, i)
	return (e and tonumber(e.bytes)) or 0
end

function conky_iphone_app_storage_size(idx, i)
	local e = conky_iphone_app_storage_entry(idx, i)
	if not e then
		return ""
	end
	local val, unit = C.split_bytes(e.bytes)
	return tostring(val) .. " " .. unit
end

function conky_iphone_app_storage_perc(idx, i)
	local dev = C.get_dev(i)
	if not dev then
		return 0
	end
	local data = load_iphone_apps_data()
	local total = tonumber(data.total_bytes) or 0
	if total <= 0 then
		return 0
	end
	local b = conky_iphone_app_storage_bytes(idx, i)
	return math.floor((b / total) * 100 + 0.5)
end

function conky_iphone_app_storage_total(i)
	local dev = C.get_dev(i)
	if not dev then
		return "0 B"
	end
	local data = load_iphone_apps_data()
	local total = tonumber(data.total_bytes) or 0
	local val, unit = C.split_bytes(total)
	return tostring(val) .. " " .. unit
end

function conky_iphone_app_storage_trash_bytes(idx, i)
	local e = conky_iphone_app_storage_entry(idx, i)
	return (e and tonumber(e.trash_bytes)) or 0
end

function conky_iphone_app_storage_trash_size(idx, i)
	local e = conky_iphone_app_storage_entry(idx, i)
	if not e then
		return ""
	end
	local val, unit = C.split_bytes(e.trash_bytes)
	return tostring(val) .. " " .. unit
end

function conky_iphone_app_storage_total_trash(i)
	local dev = C.get_dev(i)
	if not dev then
		return "0 B"
	end
	local data = load_iphone_apps_data()
	local total = tonumber(data.total_trash_bytes) or 0
	local val, unit = C.split_bytes(total)
	return tostring(val) .. " " .. unit
end

function conky_iphone_dcim_bytes(i)
	local dev = C.get_dev(i)
	if not dev then
		return 0
	end
	local data = load_iphone_apps_data()
	return (type(data.dcim) == "table" and tonumber(data.dcim.bytes)) or 0
end

function conky_iphone_dcim_size(i)
	local dev = C.get_dev(i)
	if not dev then
		return ""
	end
	local data = load_iphone_apps_data()
	if type(data.dcim) ~= "table" then
		return ""
	end
	local val, unit = C.split_bytes(data.dcim.bytes)
	return tostring(val) .. " " .. unit
end

function conky_iphone_dcim_path(i)
	local dev = C.get_dev(i)
	if not dev then
		return ""
	end
	local data = load_iphone_apps_data()
	return (type(data.dcim) == "table" and data.dcim.path) or ""
end

function conky_iphone_dcim_icon(i)
	local dev = C.get_dev(i)
	if not dev then
		return ""
	end
	local data = load_iphone_apps_data()
	return (type(data.dcim) == "table" and data.dcim.icon) or ""
end

function conky_iphone_music_tracks(i)
	local dev = C.get_dev(i)
	if not dev then
		return 0
	end
	local data = load_iphone_apps_data()
	return (type(data.music) == "table" and tonumber(data.music.tracks)) or 0
end

function conky_iphone_music_albums(i)
	local dev = C.get_dev(i)
	if not dev then
		return 0
	end
	local data = load_iphone_apps_data()
	return (type(data.music) == "table" and tonumber(data.music.albums)) or 0
end

function conky_iphone_music_bytes(i)
	local dev = C.get_dev(i)
	if not dev then
		return 0
	end
	local data = load_iphone_apps_data()
	return (type(data.music) == "table" and tonumber(data.music.bytes)) or 0
end

function conky_iphone_music_size(i)
	local dev = C.get_dev(i)
	if not dev then
		return ""
	end
	local data = load_iphone_apps_data()
	if type(data.music) ~= "table" then
		return ""
	end
	local val, unit = C.split_bytes(data.music.bytes)
	return tostring(val) .. " " .. unit
end

function conky_iphone_music_icon(i)
	local dev = C.get_dev(i)
	if not dev then
		return ""
	end
	local data = load_iphone_apps_data()
	return (type(data.music) == "table" and data.music.icon) or ""
end

------------------------------------------------------------
-- Apple Books & Audiobooks (rustunes books)
------------------------------------------------------------

local function iphone_books_raw(i)
	local dev = C.get_dev(i)
	if not dev then
		return {}
	end
	local data = load_iphone_apps_data()
	return (type(data.books) == "table") and data.books or {}
end

function conky_iphone_books_count(i)
	return tonumber(iphone_books_raw(i).count) or 0
end

function conky_iphone_books_epub_count(i)
	return tonumber(iphone_books_raw(i).epub_count) or 0
end

function conky_iphone_books_pdf_count(i)
	return tonumber(iphone_books_raw(i).pdf_count) or 0
end

function conky_iphone_books_icon(i)
	return iphone_books_raw(i).icon or ""
end

function conky_iphone_book_entry(idx, i)
	local list = iphone_books_raw(i).books
	if type(list) ~= "table" then
		return nil
	end
	return list[tonumber(idx) or 1]
end

function conky_iphone_book_id(idx, i)
	local e = conky_iphone_book_entry(idx, i)
	return (e and e.persistent_id) or ""
end

function conky_iphone_book_name(idx, i)
	local e = conky_iphone_book_entry(idx, i)
	return (e and e.name) or ""
end

function conky_iphone_book_artist(idx, i)
	local e = conky_iphone_book_entry(idx, i)
	return (e and e.artist) or ""
end

function conky_iphone_book_ext(idx, i)
	local e = conky_iphone_book_entry(idx, i)
	return (e and e.extension) or ""
end

function conky_iphone_books_audiobooks_count(i)
	return tonumber(iphone_books_raw(i).audiobooks_count) or 0
end

function conky_iphone_books_audiobooks_albums(i)
	return tonumber(iphone_books_raw(i).audiobooks_albums) or 0
end

function conky_iphone_books_audiobooks_bytes(i)
	return tonumber(iphone_books_raw(i).audiobooks_bytes) or 0
end

function conky_iphone_books_audiobooks_size(i)
	local b = iphone_books_raw(i)
	if not b.audiobooks_bytes then
		return ""
	end
	local val, unit = C.split_bytes(b.audiobooks_bytes)
	return tostring(val) .. " " .. unit
end

function conky_iphone_audiobook_entry(idx, i)
	local list = iphone_books_raw(i).audiobooks
	if type(list) ~= "table" then
		return nil
	end
	return list[tonumber(idx) or 1]
end

function conky_iphone_audiobook_pid(idx, i)
	local e = conky_iphone_audiobook_entry(idx, i)
	return (e and tostring(e.pid)) or ""
end

function conky_iphone_audiobook_title(idx, i)
	local e = conky_iphone_audiobook_entry(idx, i)
	return (e and e.title) or ""
end

function conky_iphone_audiobook_album(idx, i)
	local e = conky_iphone_audiobook_entry(idx, i)
	return (e and e.album) or ""
end

function conky_iphone_audiobook_artist(idx, i)
	local e = conky_iphone_audiobook_entry(idx, i)
	return (e and e.artist) or ""
end
