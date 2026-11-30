--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[=[
lua/iphone/battery.lua — MFi fastcharge, mobile.battery & AppleSmartBattery accessors.
]=]

local C = require("iphone.core")

local function get_idevice_battery(i)
	local dev = C.get_dev(i)
	local udid = (dev and dev.udid ~= "") and dev.udid or conky_iphone_udid(i)
	if not dev or dev.udid == "" then
		return C.load_persisted_udid(udid).battery or {}
	end
	return C.cached_iphone("iphone_battery_" .. dev.udid, 15, 5, function()
		local out = C.run_idevice_cmd("ideviceinfo -u " .. dev.udid .. " -q com.apple.mobile.battery")
		local t, ok = C.parse_kv_output(out)
		if ok then
			C.save_persisted_section(dev.udid, "battery", t)
			return t, true
		end
		return C.load_persisted_udid(dev.udid).battery or {}, false
	end)
end

local function get_smart_battery(i)
	local dev = C.get_dev(i)
	local udid = (dev and dev.udid ~= "") and dev.udid or conky_iphone_udid(i)
	if not dev or dev.udid == "" then
		return C.load_persisted_udid(udid).smart_battery or {}
	end
	return C.cached_iphone("iphone_smartbatt_" .. dev.udid, 60, 10, function()
		local xml = C.run_idevice_cmd("idevicediagnostics -u " .. dev.udid .. " ioregentry AppleSmartBattery")
		if xml == "" or not xml:find("<plist") then
			return C.load_persisted_udid(dev.udid).smart_battery or {}, false
		end
		local info = {}
		for k, ttype, val in xml:gmatch("<key>([^<]+)</key>%s*<(%w+)>([^<]*)</%w+>") do
			if ttype == "integer" then
				local n = tonumber(val)
				if n and (info[k] == nil or info[k] == 0) then
					info[k] = n
				end
			elseif ttype == "string" then
				if info[k] == nil or info[k] == "" then
					info[k] = val
				end
			end
		end
		for k, bval in xml:gmatch("<key>([^<]+)</key>%s*<(%a+)/>") do
			if bval == "true" or bval == "false" then
				info[k] = (bval == "true")
			end
		end
		local ok = (info.CycleCount ~= nil or info.DesignCapacity ~= nil)
		if ok then
			C.save_persisted_section(dev.udid, "smart_battery", info)
			return info, true
		end
		return C.load_persisted_udid(dev.udid).smart_battery or {}, false
	end)
end

------------------------------------------------------------
-- MFi Fastcharge (Sysfs)
------------------------------------------------------------

function conky_iphone_charge_type(i)
	local dev = C.get_dev(i)
	if not dev then
		return "N/A"
	end
	local psy_dir = dev.usb_path .. "power_supply"
	if lfs and lfs.attributes(psy_dir, "mode") == "directory" then
		for entry in lfs.dir(psy_dir) do
			if entry ~= "." and entry ~= ".." then
				local ct = read_file(psy_dir .. "/" .. entry .. "/charge_type")
				if ct and ct ~= "" then
					return ct
				end
			end
		end
	end
	if dev.busnum > 0 and dev.devnum > 0 then
		local p1 = string.format("/sys/class/power_supply/apple_mfi_fastcharge_%d-%d/charge_type", dev.busnum, dev.devnum)
		local ct1 = read_file(p1)
		if ct1 and ct1 ~= "" then
			return ct1
		end
	end
	local path = "/sys/class/power_supply/apple_mfi_fastcharge_" .. dev.port .. "/charge_type"
	local ct = read_file(path)
	if ct and ct ~= "" then
		return ct
	end
	return "N/A"
end

function iphone_is_fastcharging(i)
	return conky_iphone_charge_type(i) == "Fast"
end

function conky_iphone_is_fastcharging(i)
	return iphone_is_fastcharging(i) and 1 or 0
end

------------------------------------------------------------
-- Battery & AppleSmartBattery Accessors
------------------------------------------------------------

function conky_iphone_battery_perc(i)
	if iphone_is_connected(i) then
		local b = get_idevice_battery(i)
		if b.BatteryCurrentCapacity then
			return math.min(100, math.max(0, tonumber(b.BatteryCurrentCapacity) or 0))
		end
	end
	if conky_tether_battery_perc then
		local tb = conky_tether_battery_perc()
		if tb and tb > 0 then
			return tb
		end
	end
	if conky_icloud_device_battery then
		local ib = conky_icloud_device_battery(i)
		if ib and ib > 0 then
			return ib
		end
	end
	local b = get_idevice_battery(i)
	if b.BatteryCurrentCapacity then
		return math.min(100, math.max(0, tonumber(b.BatteryCurrentCapacity) or 0))
	end
	local sb = get_smart_battery(i)
	if sb.CurrentCapacity then
		return math.min(100, math.max(0, tonumber(sb.CurrentCapacity) or 0))
	end
	local udid = conky_iphone_udid(i)
	local ld = C.get_lockdown_plist_data(udid)
	local pct = C.read_upower_last_charge(ld.upower_usb_file) or C.read_upower_last_charge(ld.upower_bt_file)
	return pct and math.min(100, math.max(0, math.floor(pct + 0.5))) or 0
end

function iphone_is_charging(i)
	local b = get_idevice_battery(i)
	if b.BatteryIsCharging ~= nil then
		return b.BatteryIsCharging == "true"
	end
	local sb = get_smart_battery(i)
	if sb.IsCharging ~= nil then
		return sb.IsCharging == true
	end
	local ct = conky_iphone_charge_type(i)
	return ct == "Fast" or ct == "Trickle"
end

function conky_iphone_is_charging(i)
	return iphone_is_charging(i) and 1 or 0
end

function conky_iphone_battery_status(i)
	if not iphone_is_connected(i) then
		return "N/A"
	end
	local b = get_idevice_battery(i)
	if b.FullyCharged == "true" or tonumber(b.BatteryCurrentCapacity) == 100 then
		return C.tr("Full")
	elseif b.BatteryIsCharging == "true" then
		return C.tr("Charging")
	elseif b.ExternalConnected == "true" then
		return C.tr("Not Charging")
	end
	local ct = conky_iphone_charge_type(i)
	if ct == "Fast" or ct == "Trickle" then
		return C.tr("Charging")
	end
	return C.tr("Discharging")
end

function conky_iphone_battery_cycles(i)
	local sb = get_smart_battery(i)
	return tonumber(sb.CycleCount) or 0
end

function conky_iphone_battery_design_cap(i)
	local sb = get_smart_battery(i)
	local cap = tonumber(sb.DesignCapacity) or 0
	return tostring(cap) .. " mAh"
end

function conky_iphone_battery_full_cap(i)
	local sb = get_smart_battery(i)
	local cap = tonumber(sb.NominalChargeCapacity) or tonumber(sb.AppleRawMaxCapacity) or 0
	return tostring(cap) .. " mAh"
end

function conky_iphone_battery_health(i)
	local sb = get_smart_battery(i)
	local design = tonumber(sb.DesignCapacity) or 0
	local full = tonumber(sb.NominalChargeCapacity) or tonumber(sb.AppleRawMaxCapacity) or 0
	if design <= 0 or full <= 0 then
		return 0
	end
	return math.min(100, math.max(0, math.floor((full / design) * 100 + 0.5)))
end

function conky_iphone_battery_temp(i)
	local sb = get_smart_battery(i)
	local t = tonumber(sb.Temperature)
	if t and t > 0 then
		return string.format("%.1f °C", t > 150 and (t / 100) or t)
	end
	local vt = tonumber(sb.AverageBattVirtualTemp) or tonumber(sb.AverageBattSkinTemp)
	if vt and vt > 0 then
		return string.format("%.1f °C", vt > 150 and (vt / 100) or vt)
	end
	return "0.0 °C"
end

function conky_iphone_battery_voltage(i)
	local sb = get_smart_battery(i)
	local mv = tonumber(sb.Voltage)
	if not mv or mv <= 0 then
		return "0.00 V"
	end
	return string.format("%.2f V", mv / 1000)
end

function conky_iphone_battery_current(i)
	local sb = get_smart_battery(i)
	local ma = tonumber(sb.InstantAmperage)
	if not ma then
		return "0 mA"
	end
	if ma > 32767 and ma <= 65535 then
		ma = ma - 65536
	end
	return tostring(ma) .. " mA"
end

function conky_iphone_charger_watts(i)
	local sb = get_smart_battery(i)
	local w = tonumber(sb.Watts)
	if not w or w <= 0 then
		return "0 W"
	end
	return tostring(w) .. " W"
end
