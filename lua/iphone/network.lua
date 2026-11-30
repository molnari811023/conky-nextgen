--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[=[
lua/iphone/network.lua — USB Tethering (ipheth) & GVFS / iFuse mounts.
]=]

local C = require("iphone.core")

------------------------------------------------------------
-- USB Tethering (ipheth)
------------------------------------------------------------

function conky_iphone_tether_iface(i)
	local dev = C.get_dev(i)
	if not dev then
		return ""
	end
	return cached("iphone_tether_iface_" .. dev.port, 5, function()
		if not lfs or lfs.attributes("/sys/class/net", "mode") ~= "directory" then
			return ""
		end
		local pattern = "/" .. dev.port:gsub("%-", "%%-"):gsub("%.", "%%.") .. "/"
		for iface in lfs.dir("/sys/class/net") do
			if iface ~= "." and iface ~= ".." and iface ~= "lo" then
				local target = lfs.symlinkattributes("/sys/class/net/" .. iface, "target")
				if target and target:find(pattern) then
					return iface
				end
			end
		end
		return ""
	end)
end

function iphone_tether_active(i)
	local iface = conky_iphone_tether_iface(i)
	if iface == "" then
		return false
	end
	return read_file("/sys/class/net/" .. iface .. "/carrier") == "1"
end

function conky_iphone_tether_active(i)
	return iphone_tether_active(i) and 1 or 0
end

function conky_iphone_tether_state(i)
	local iface = conky_iphone_tether_iface(i)
	if iface == "" then
		return "N/A"
	end
	local st = read_file("/sys/class/net/" .. iface .. "/operstate")
	return (st and st ~= "") and st or "down"
end

function conky_iphone_tether_mac(i)
	local iface = conky_iphone_tether_iface(i)
	if iface == "" then
		return "N/A"
	end
	local mac = read_file("/sys/class/net/" .. iface .. "/address")
	return (mac and mac ~= "") and mac:upper() or "N/A"
end

function conky_iphone_tether_rx_bytes(i)
	local iface = conky_iphone_tether_iface(i)
	if iface == "" then
		return 0
	end
	return read_num("/sys/class/net/" .. iface .. "/statistics/rx_bytes") or 0
end

function conky_iphone_tether_tx_bytes(i)
	local iface = conky_iphone_tether_iface(i)
	if iface == "" then
		return 0
	end
	return read_num("/sys/class/net/" .. iface .. "/statistics/tx_bytes") or 0
end

function conky_iphone_tether_rx(i)
	local val, unit = C.split_bytes(conky_iphone_tether_rx_bytes(i))
	return tostring(val) .. " " .. unit
end

function conky_iphone_tether_rx_unit(i)
	local _, unit = C.split_bytes(conky_iphone_tether_rx_bytes(i))
	return unit
end

function conky_iphone_tether_tx(i)
	local val, unit = C.split_bytes(conky_iphone_tether_tx_bytes(i))
	return tostring(val) .. " " .. unit
end

function conky_iphone_tether_tx_unit(i)
	local _, unit = C.split_bytes(conky_iphone_tether_tx_bytes(i))
	return unit
end

------------------------------------------------------------
-- GVFS / iFuse Mounts
------------------------------------------------------------

local function unescape_mount(s)
	return (s:gsub("\\(%d%d%d)", function(oct)
		local n = tonumber(oct, 8)
		return n and string.char(n) or oct
	end))
end

local function get_gvfs_base_dir()
	local uid = lfs and lfs.attributes("/proc/self", "uid")
	if uid then
		local p = "/run/user/" .. tostring(uid) .. "/gvfs"
		if lfs.attributes(p, "mode") == "directory" then
			return p
		end
	end
	if lfs and lfs.attributes("/run/user", "mode") == "directory" then
		for entry in lfs.dir("/run/user") do
			if entry:match("^%d+$") then
				local p = "/run/user/" .. entry .. "/gvfs"
				if lfs.attributes(p, "mode") == "directory" then
					return p
				end
			end
		end
	end
	return nil
end

function conky_iphone_mount_info(i)
	local idx = tonumber(i) or 1
	local dev = C.get_dev(idx)
	local key = dev and ("iphone_mnt_" .. dev.port) or ("iphone_mnt_idx_" .. idx)
	return cached(key, 3, function()
		local gvfs_base = get_gvfs_base_dir()
		if gvfs_base and lfs then
			local afc_root, afc_app, gphoto_match
			local afc_all = {}
			for entry in lfs.dir(gvfs_base) do
				if entry ~= "." and entry ~= ".." then
					local full = gvfs_base .. "/" .. entry
					if starts_with(entry, "afc:host=") then
						afc_all[#afc_all + 1] = full
						if dev then
							local matches_dev = (dev.udid ~= "" and entry:find(dev.udid, 1, true))
								or (dev.serial ~= "" and entry:find(dev.serial, 1, true))
							if matches_dev then
								if not entry:find(",port=") then
									afc_root = full
								else
									afc_app = afc_app or full
								end
							end
						end
					elseif starts_with(entry, "gphoto2:host=") and dev then
						local usb_tag1 = (dev.busnum > 0 and dev.devnum > 0)
							and string.format("%03d%%2C%03d", dev.busnum, dev.devnum)
							or nil
						local usb_tag2 = (dev.busnum > 0 and dev.devnum > 0)
							and string.format("%03d,%03d", dev.busnum, dev.devnum)
							or nil
						if (dev.serial ~= "" and entry:find(dev.serial, 1, true))
							or (usb_tag1 and entry:find(usb_tag1, 1, true))
							or (usb_tag2 and entry:find(usb_tag2, 1, true))
						then
							gphoto_match = full
						end
					end
				end
			end
			if afc_root then
				return { path = afc_root, type = "gvfs-afc" }
			elseif afc_app then
				return { path = afc_app, type = "gvfs-afc" }
			elseif gphoto_match then
				return { path = gphoto_match, type = "gvfs-gphoto2" }
			elseif not dev and afc_all[idx] then
				table.sort(afc_all)
				return { path = afc_all[idx], type = "gvfs-afc" }
			end
		end

		local f = io.open("/proc/mounts", "r")
		if f then
			local ifuse_mounts = {}
			for line in f:lines() do
				local src, mnt, fstype = line:match("^(%S+)%s+(%S+)%s+(%S+)")
				if src and mnt and (fstype:find("ifuse") or src:find("ifuse") or src:find("afc://")) then
					local clean_mnt = unescape_mount(mnt)
					if dev and dev.udid ~= "" and (src:find(dev.udid, 1, true) or clean_mnt:find(dev.udid, 1, true)) then
						f:close()
						return { path = clean_mnt, type = "ifuse" }
					end
					ifuse_mounts[#ifuse_mounts + 1] = clean_mnt
				end
			end
			f:close()
			if ifuse_mounts[idx] then
				return { path = ifuse_mounts[idx], type = "ifuse" }
			end
		end

		return { path = "", type = "N/A" }
	end)
end

function conky_iphone_mount_path(i)
	return conky_iphone_mount_info(i).path or ""
end

function conky_iphone_mount_type(i)
	return conky_iphone_mount_info(i).type or "N/A"
end

function conky_iphone_gvfs_path(i)
	local info = conky_iphone_mount_info(i)
	if info.type == "gvfs-afc" or info.type == "gvfs-gphoto2" then
		return info.path
	end
	return ""
end

function iphone_is_mounted(i)
	return conky_iphone_mount_path(i) ~= ""
end

function conky_iphone_is_mounted(i)
	return iphone_is_mounted(i) and 1 or 0
end
