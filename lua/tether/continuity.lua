--{{{
--  Conky NextGen Framework
--  Author: István Molnár
--  GitHub: https://github.com/molnari811023/conky-nextgen
--  Description: Modular Conky UI framework (Lua engine + Bash backend)
--}}}
--[=[
lua/tether/continuity.lua — ANCS notifications, MAP messages, HFP calls, PBAP contacts & AirPods telemetry.
]=]

local T = require("tether.core")

------------------------------------------------------------
-- Continuity Notifications (ANCS)
------------------------------------------------------------

function conky_tether_notifications_list()
	return T.get_notifications()
end
conky_iphone_notifications_list = conky_tether_notifications_list

function conky_tether_notifications_count()
	return #T.get_notifications()
end
conky_iphone_notifications_count = conky_tether_notifications_count

function conky_tether_last_notif_app(idx)
	local n = T.get_notifications()[tonumber(idx) or 1]
	return (n and n.app and n.app ~= "") and n.app or ""
end
conky_iphone_last_notif_app = conky_tether_last_notif_app

function conky_tether_last_notif_title(idx)
	local n = T.get_notifications()[tonumber(idx) or 1]
	return (n and n.title and n.title ~= "") and n.title or ""
end
conky_iphone_last_notif_title = conky_tether_last_notif_title

function conky_tether_last_notif_body(idx)
	local n = T.get_notifications()[tonumber(idx) or 1]
	return (n and n.body and n.body ~= "") and n.body or ""
end
conky_iphone_last_notif_body = conky_tether_last_notif_body

------------------------------------------------------------
-- Messages (MAP / SMS / iMessage)
------------------------------------------------------------

function conky_tether_threads_list()
	return T.get_threads()
end
conky_iphone_threads_list = conky_tether_threads_list

function conky_tether_threads_count()
	return #T.get_threads()
end
conky_iphone_threads_count = conky_tether_threads_count

function conky_tether_unread_messages()
	local total = 0
	for _, th in ipairs(T.get_threads()) do
		total = total + (tonumber(th.unread) or 0)
	end
	return total
end
conky_iphone_unread_messages = conky_tether_unread_messages

function conky_tether_msg_sender(idx)
	local th = T.get_threads()[tonumber(idx) or 1]
	if not th then
		return ""
	end
	return (th.name and th.name ~= "") and th.name or (th.address or "")
end
conky_iphone_msg_sender = conky_tether_msg_sender

function conky_tether_msg_preview(idx)
	local th = T.get_threads()[tonumber(idx) or 1]
	if not th or not th.preview then
		return ""
	end
	return (th.preview:gsub("[\r\n]+", " "))
end
conky_iphone_msg_preview = conky_tether_msg_preview

function conky_tether_msg_time(idx)
	local th = T.get_threads()[tonumber(idx) or 1]
	local ts = th and tonumber(th.timestamp)
	if not ts or ts <= 0 then
		return ""
	end
	return os.date("%Y-%m-%d %H:%M", ts)
end
conky_iphone_msg_time = conky_tether_msg_time

function conky_tether_msg_unread(idx)
	local th = T.get_threads()[tonumber(idx) or 1]
	return th and (tonumber(th.unread) or 0) or 0
end
conky_iphone_msg_unread = conky_tether_msg_unread

------------------------------------------------------------
-- Cellular & Calls (HFP & Call History)
------------------------------------------------------------

function conky_tether_operator()
	local btc = T.get_bt_conn()
	if type(btc.calls) == "table" and btc.calls.operator and btc.calls.operator ~= "" then
		return btc.calls.operator
	end
	return "N/A"
end
conky_iphone_operator = conky_tether_operator

function conky_tether_signal_bars()
	local btc = T.get_bt_conn()
	if type(btc.calls) == "table" and tonumber(btc.calls.signal) then
		return math.min(5, math.max(0, math.floor(tonumber(btc.calls.signal) + 0.5)))
	end
	return 0
end
conky_iphone_signal_bars = conky_tether_signal_bars

function tether_is_roaming()
	local btc = T.get_bt_conn()
	return type(btc.calls) == "table" and btc.calls.roaming == true
end
iphone_is_roaming = tether_is_roaming

function conky_tether_is_roaming()
	return tether_is_roaming() and 1 or 0
end
conky_iphone_is_roaming = conky_tether_is_roaming

function conky_tether_active_calls()
	local list = T.get_calls()
	if #list > 0 then
		return #list
	end
	local btc = T.get_bt_conn()
	if type(btc.calls) == "table" and tonumber(btc.calls.calls) then
		return tonumber(btc.calls.calls) or 0
	end
	return 0
end
conky_iphone_active_calls = conky_tether_active_calls

function conky_tether_call_state()
	local list = T.get_calls()
	if list[1] and list[1].state and list[1].state ~= "" then
		return list[1].state
	end
	local btc = T.get_bt_conn()
	if type(btc.calls) == "table" and btc.calls.state and btc.calls.state ~= "" then
		return btc.calls.state
	end
	return ""
end
conky_iphone_call_state = conky_tether_call_state

function conky_tether_call_history_count()
	return #T.get_call_history()
end
conky_iphone_call_history_count = conky_tether_call_history_count

function conky_tether_missed_calls_count()
	local count = 0
	for _, c in ipairs(T.get_call_history()) do
		if c.type == "missed" then
			count = count + 1
		end
	end
	return count
end
conky_iphone_missed_calls_count = conky_tether_missed_calls_count

function conky_tether_last_call_name(idx)
	local c = T.get_call_history()[tonumber(idx) or 1]
	if not c then
		return ""
	end
	return (c.name and c.name ~= "") and c.name or (c.number or "")
end
conky_iphone_last_call_name = conky_tether_last_call_name

function conky_tether_last_call_type(idx)
	local c = T.get_call_history()[tonumber(idx) or 1]
	return (c and c.type) or ""
end
conky_iphone_last_call_type = conky_tether_last_call_type

function conky_tether_last_call_time(idx)
	local c = T.get_call_history()[tonumber(idx) or 1]
	local ts = c and tonumber(c.timestamp)
	if not ts or ts <= 0 then
		return ""
	end
	return os.date("%Y-%m-%d %H:%M", ts)
end
conky_iphone_last_call_time = conky_tether_last_call_time

------------------------------------------------------------
-- Contacts (PBAP) & AirPods (AAP)
------------------------------------------------------------

function conky_tether_contacts_count()
	return #T.get_contacts()
end
conky_iphone_contacts_count = conky_tether_contacts_count

function conky_tether_contact_name(idx)
	local c = T.get_contacts()[tonumber(idx) or 1]
	return (c and c.name and c.name ~= "") and c.name or ""
end

function conky_tether_contact_phone(idx)
	local c = T.get_contacts()[tonumber(idx) or 1]
	if not c then
		return ""
	end
	if type(c.phones) == "table" and c.phones[1] then
		return tostring(c.phones[1])
	end
	return c.phone or c.number or ""
end

function tether_airpods_connected()
	local ap = T.get_airpods()
	return ap.status ~= nil and ap.status ~= "idle" and ap.status ~= ""
end
iphone_airpods_connected = tether_airpods_connected

function conky_tether_airpods_connected()
	return tether_airpods_connected() and 1 or 0
end
conky_iphone_airpods_connected = conky_tether_airpods_connected

function conky_tether_airpods_name()
	local ap = T.get_airpods()
	return (ap.name and ap.name ~= "") and ap.name or "N/A"
end
conky_iphone_airpods_name = conky_tether_airpods_name

function conky_tether_airpods_left()
	local v = tonumber(T.get_airpods().left)
	if not v or v < 0 then
		return 0
	end
	return math.min(100, math.max(0, math.floor(v + 0.5)))
end
conky_iphone_airpods_left = conky_tether_airpods_left

function conky_tether_airpods_right()
	local v = tonumber(T.get_airpods().right)
	if not v or v < 0 then
		return 0
	end
	return math.min(100, math.max(0, math.floor(v + 0.5)))
end
conky_iphone_airpods_right = conky_tether_airpods_right

function conky_tether_airpods_case()
	local v = tonumber(T.get_airpods().case)
	if not v or v < 0 then
		return 0
	end
	return math.min(100, math.max(0, math.floor(v + 0.5)))
end
conky_iphone_airpods_case = conky_tether_airpods_case
