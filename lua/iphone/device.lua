--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[=[
lua/iphone/device.lua — USB sysfs & libimobiledevice device identification accessors.
]=]

local C = require("iphone.core")

local function get_idevice_general(i)
	local dev = C.get_dev(i)
	local udid = (dev and dev.udid ~= "") and dev.udid or conky_iphone_udid(i)
	if not dev or dev.udid == "" then
		return C.load_persisted_udid(udid).general or {}
	end
	return C.cached_iphone("iphone_general_" .. dev.udid, 3600, 5, function()
		local out = C.run_idevice_cmd("ideviceinfo -u " .. dev.udid)
		local t, ok = C.parse_kv_output(out)
		if ok then
			C.save_persisted_section(dev.udid, "general", t)
			return t, true
		end
		return C.load_persisted_udid(dev.udid).general or {}, false
	end)
end

------------------------------------------------------------
-- USB Sysfs Metrics
------------------------------------------------------------

function conky_iphone_usb_speed(i)
	local base = get_iphone_usb_path(i)
	if not base then
		return "N/A"
	end
	local spd = read_file(base .. "speed")
	return (spd and spd ~= "") and (spd .. " Mbps") or "N/A"
end

function conky_iphone_usb_version(i)
	local base = get_iphone_usb_path(i)
	if not base then
		return "N/A"
	end
	local ver = read_file(base .. "version")
	return (ver and ver ~= "") and ver:gsub("^%s+", "") or "N/A"
end

function conky_iphone_usb_max_power(i)
	local base = get_iphone_usb_path(i)
	if not base then
		return "N/A"
	end
	local pwr = read_file(base .. "bMaxPower")
	return (pwr and pwr ~= "") and pwr or "N/A"
end

function conky_iphone_usb_power_status(i)
	local base = get_iphone_usb_path(i)
	if not base then
		return "N/A"
	end
	local st = read_file(base .. "power/runtime_status")
	return (st and st ~= "") and st or "N/A"
end

function conky_iphone_connected_time(i)
	local base = get_iphone_usb_path(i)
	if not base then
		return "00" .. C.tr("minute_short")
	end
	local ms = read_num(base .. "power/connected_duration")
	if not ms or ms <= 0 then
		return "00" .. C.tr("minute_short")
	end
	local sec = math.floor(ms / 1000)
	local h = math.floor(sec / 3600)
	local m = math.floor((sec % 3600) / 60)
	local s = sec % 60
	if h > 0 then
		return string.format("%02d%s %02d%s %02d%s", h, C.tr("hour_short"), m, C.tr("minute_short"), s, C.tr("second_short"))
	end
	return string.format("%02d%s %02d%s", m, C.tr("minute_short"), s, C.tr("second_short"))
end

------------------------------------------------------------
-- Device Identification Accessors
------------------------------------------------------------

function conky_iphone_name(i)
	local gen = get_idevice_general(i)
	if gen.DeviceName and gen.DeviceName ~= "" then
		return gen.DeviceName
	end
	if conky_tether_bt_name then
		local tname = conky_tether_bt_name()
		if tname and tname ~= "" then
			return tname
		end
	end
	local udid = conky_iphone_udid(i)
	local ld = C.get_lockdown_plist_data(udid)
	if ld.upower_name and ld.upower_name ~= "" then
		return ld.upower_name
	end
	return iphone_is_connected(i) and "iPhone" or "N/A"
end

function conky_iphone_product_type(i)
	local gen = get_idevice_general(i)
	return gen.ProductType or "N/A"
end

function conky_iphone_model(i)
	local pt = conky_iphone_product_type(i)
	if pt ~= "N/A" then
		return C.IPHONE_MODELS[pt] or pt
	end
	return iphone_is_connected(i) and "iPhone" or "N/A"
end

function conky_iphone_model_number(i)
	local gen = get_idevice_general(i)
	if gen.ModelNumber and gen.ModelNumber ~= "" then
		return gen.ModelNumber .. (gen.RegionInfo or "")
	end
	return "N/A"
end

function conky_iphone_hw_model(i)
	local gen = get_idevice_general(i)
	return gen.HardwareModel or "N/A"
end

function conky_iphone_cpu_arch(i)
	local gen = get_idevice_general(i)
	return gen.CPUArchitecture or "N/A"
end

function conky_iphone_ios_version(i)
	local gen = get_idevice_general(i)
	return gen.ProductVersion or "N/A"
end

function conky_iphone_build_version(i)
	local gen = get_idevice_general(i)
	return gen.BuildVersion or "N/A"
end

function conky_iphone_ios_full(i)
	local ver = conky_iphone_ios_version(i)
	local bld = conky_iphone_build_version(i)
	if ver ~= "N/A" and bld ~= "N/A" then
		return ver .. " (" .. bld .. ")"
	end
	return ver
end

function conky_iphone_serial(i)
	local gen = get_idevice_general(i)
	if gen.SerialNumber and gen.SerialNumber ~= "" then
		return gen.SerialNumber
	end
	local raw = conky_iphone_serial_raw(i)
	return (raw ~= "") and raw or "N/A"
end

function conky_iphone_imei(i)
	local gen = get_idevice_general(i)
	return gen.InternationalMobileEquipmentIdentity or "N/A"
end

function conky_iphone_phone_number(i)
	local gen = get_idevice_general(i)
	return gen.PhoneNumber or "N/A"
end

function conky_iphone_sim_status(i)
	local gen = get_idevice_general(i)
	local s = gen.SIMStatus
	if not s or s == "" then
		return "N/A"
	end
	if s:find("Ready") then
		return "Ready"
	elseif s:find("NotInserted") then
		return "No SIM"
	elseif s:find("PIN") then
		return "PIN Locked"
	end
	return s:gsub("^kCTSIMSupportSIMStatus", "")
end

function conky_iphone_wifi_mac(i)
	local gen = get_idevice_general(i)
	if gen.WiFiAddress and gen.WiFiAddress ~= "" then
		return gen.WiFiAddress:upper()
	end
	local udid = conky_iphone_udid(i)
	local ld = C.get_lockdown_plist_data(udid)
	if ld.wifi_mac and ld.wifi_mac ~= "" then
		return ld.wifi_mac:upper()
	end
	return "N/A"
end

function conky_iphone_bt_mac(i)
	local gen = get_idevice_general(i)
	if gen.BluetoothAddress and gen.BluetoothAddress ~= "" then
		return gen.BluetoothAddress:upper()
	end
	if conky_tether_bt_mac then
		local tmac = conky_tether_bt_mac()
		if tmac and tmac ~= "N/A" and tmac ~= "" then
			return tmac
		end
	end
	local udid = conky_iphone_udid(i)
	local ld = C.get_lockdown_plist_data(udid)
	if ld.bt_mac and ld.bt_mac ~= "" then
		return ld.bt_mac:upper()
	end
	return "N/A"
end
