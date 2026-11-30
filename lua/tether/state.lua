--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[=[
lua/tether/state.lua — Daemon, Bluetooth, Wi-Fi, BLE & Continuity profile state accessors.
]=]

local T = require("tether.core")

function tether_running()
	return T.get_sock_path() ~= nil
end
iphone_tether_running = tether_running

function conky_tether_running()
	return tether_running() and 1 or 0
end
conky_iphone_tether_running = conky_tether_running

function tether_bt_connected()
	if T.get_bt_iphone_input() ~= nil then
		return true
	end
	local btc = T.get_bt_conn()
	return btc.classic_connected == true or btc.le_connected == true
end
iphone_bt_connected = tether_bt_connected

function conky_tether_bt_connected()
	return tether_bt_connected() and 1 or 0
end
conky_iphone_bt_connected = conky_tether_bt_connected

function conky_tether_bt_name()
	local bt = T.get_bt_iphone_input()
	if bt and bt.name ~= "" then
		return bt.name
	end
	local snap = T.get_snapshot()
	if type(snap.paired_devices) == "table" and snap.paired_devices[1] and snap.paired_devices[1].device_name then
		return snap.paired_devices[1].device_name
	end
	return ""
end
conky_iphone_bt_name = conky_tether_bt_name

function conky_tether_bt_mac()
	local btc = T.get_bt_conn()
	if type(btc.calls) == "table" and btc.calls.address and btc.calls.address ~= "" then
		return btc.calls.address:upper()
	end
	local tcfg = T.get_config()
	if tcfg.device_address and tcfg.device_address ~= "" then
		return tcfg.device_address:upper()
	end
	return "N/A"
end

function conky_tether_battery_perc()
	local btc = T.get_bt_conn()
	if tonumber(btc.battery) and tonumber(btc.battery) > 0 then
		return math.min(100, math.max(0, math.floor(tonumber(btc.battery) + 0.5)))
	end
	if type(btc.calls) == "table" and tonumber(btc.calls.battery) and tonumber(btc.calls.battery) > 0 then
		return math.min(100, math.max(0, math.floor(tonumber(btc.calls.battery) + 0.5)))
	end
	return 0
end

function tether_wifi_connected()
	local snap = T.get_snapshot()
	return type(snap.connected_clients) == "table" and #snap.connected_clients > 0
end
iphone_wifi_connected = tether_wifi_connected

function conky_tether_wifi_connected()
	return tether_wifi_connected() and 1 or 0
end
conky_iphone_wifi_connected = conky_tether_wifi_connected

function tether_le_connected()
	return T.get_bt_conn().le_connected == true
end
iphone_le_connected = tether_le_connected

function conky_tether_le_connected()
	return tether_le_connected() and 1 or 0
end
conky_iphone_le_connected = conky_tether_le_connected

function iphone_any_connected(i)
	local usb_ok = iphone_usb_connected and iphone_usb_connected(i) or false
	return usb_ok or tether_bt_connected() or tether_wifi_connected()
end

function conky_iphone_any_connected(i)
	return iphone_any_connected(i) and 1 or 0
end

function conky_iphone_conn_type(i)
	local parts = {}
	if iphone_usb_connected and iphone_usb_connected(i) then
		parts[#parts + 1] = "USB"
	end
	if tether_wifi_connected() then
		parts[#parts + 1] = "Wi-Fi"
	end
	if tether_bt_connected() then
		parts[#parts + 1] = "BT"
	end
	if #parts == 0 then
		return "N/A"
	end
	return table.concat(parts, " + ")
end
conky_tether_conn_type = conky_iphone_conn_type

function conky_tether_wifi_ip()
	local snap = T.get_snapshot()
	if type(snap.connected_clients) == "table" and snap.connected_clients[1] then
		local c = snap.connected_clients[1]
		return c.ip or c.address or c.host or "N/A"
	end
	return "N/A"
end
conky_iphone_wifi_ip = conky_tether_wifi_ip

function tether_clipboard_sync()
	return T.get_snapshot().clipboard_available == true
end
iphone_clipboard_sync = tether_clipboard_sync

function conky_tether_clipboard_sync()
	return tether_clipboard_sync() and 1 or 0
end
conky_iphone_clipboard_sync = conky_tether_clipboard_sync

function tether_ancs_active()
	return T.get_bt_conn().ancs_ready == true
end
iphone_ancs_active = tether_ancs_active

function conky_tether_ancs_active()
	return tether_ancs_active() and 1 or 0
end
conky_iphone_ancs_active = conky_tether_ancs_active

function tether_map_active()
	return T.get_bt_conn().map_open == true
end
iphone_map_active = tether_map_active

function conky_tether_map_active()
	return tether_map_active() and 1 or 0
end
conky_iphone_map_active = conky_tether_map_active

function tether_pbap_active()
	return T.get_bt_conn().pbap_open == true
end
iphone_pbap_active = tether_pbap_active

function conky_tether_pbap_active()
	return tether_pbap_active() and 1 or 0
end
conky_iphone_pbap_active = conky_tether_pbap_active
