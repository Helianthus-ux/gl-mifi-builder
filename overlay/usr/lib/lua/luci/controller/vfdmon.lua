module("luci.controller.vfdmon", package.seeall)

local MAX_CHANNELS = 4

function index()
	entry({"admin", "network", "vfdmon"}, template("vfdmon"), _("变频器数据曲线"), 92).leaf = true
	entry({"admin", "network", "vfdmon", "data"}, call("action_data")).leaf = true
	entry({"admin", "network", "vfdmon", "apply"}, call("action_apply")).leaf = true
end

local function uci_get(key)
	local h = io.popen("uci -q get vfdmon.main." .. key .. " 2>/dev/null")
	if not h then return "" end
	local v = h:read("*l")
	h:close()
	return v or ""
end

local function shquote(s)
	s = tostring(s or ""):gsub("'", "'\\''")
	return "'" .. s .. "'"
end

local function uci_set(section, key, val)
	os.execute("uci -q set " .. section .. "." .. key .. "=" .. shquote(val))
end

local function channel_files(idx)
	return "/etc/vfdmon/items" .. (idx > 1 and tostring(idx) or "") .. ".csv"
end

-- Return ordered channel configs with their item CSV text loaded
local function load_channels()
	local mon = require "plcgw.monitor"
	local chans = {}
	for i = 1, MAX_CHANNELS do
		local id = "ch" .. i
		local h = io.popen("uci -q get vfdmon." .. id .. ".name 2>/dev/null")
		local name = h and h:read("*l") or nil
		if h then h:close() end
		local function get(k, d)
			local p = io.popen("uci -q get vfdmon." .. id .. "." .. k .. " 2>/dev/null")
			local v = p and p:read("*l") or nil
			if p then p:close() end
			return (v and v ~= "") and v or d
		end
		local file = get("items_file", channel_files(i))
		local text = mon.load_items(file) or ""
		chans[i] = {
			id = id, idx = i,
			name = name or ("通道" .. i),
			enabled = get("enabled", "0") == "1",
			device = get("device", i == 1 and "auto" or ""),
			baud = get("baud", "19200"),
			parity = get("parity", "EVEN"),
			items_file = file,
			items_text = text
		}
	end
	return chans
end

function action_data()
	local http = require "luci.http"
	local mon = require "plcgw.monitor"

	local chans = load_channels()
	local hist = mon.read_history()
	local all_items, chan_info = {}, {}
	for _, ch in ipairs(chans) do
		local items = mon.parse_items(ch.items_text, ch.id)
		for _, it in ipairs(items) do it.channel_name = ch.name end
		for _, it in ipairs(items) do all_items[#all_items + 1] = it end
		chan_info[#chan_info + 1] = string.format(
			'{"id":%s,"name":%s,"enabled":%s,"device":%s,"baud":%s}',
			mon.jstr(ch.id), mon.jstr(ch.name), ch.enabled and "true" or "false",
			mon.jstr(ch.device), mon.jstr(ch.baud))
	end

	local errf = io.open("/tmp/vfdmon/last_error", "r")
	local last_err = errf and errf:read("*a") or ""
	if errf then errf:close() end
	last_err = last_err:gsub("[\r\n]+", " ")

	local payload = string.format(
		'{"enabled":%s,"interval":%s,"now":%d,"last_error":%s,"channels":[%s],"series":%s}',
		uci_get("enabled") == "1" and "true" or "false",
		tostring(tonumber(uci_get("interval")) or 5),
		os.time(),
		mon.jstr(last_err),
		table.concat(chan_info, ","),
		mon.series_json(all_items, hist)
	)
	http.header("Content-Type", "application/json; charset=utf-8")
	http.write(payload)
end

function action_apply()
	local http = require "luci.http"
	local dispatcher = require "luci.dispatcher"
	local mon = require "plcgw.monitor"

	local interval = tonumber(http.formvalue("interval")) or 5
	if interval < 1 then interval = 1 end
	if interval > 600 then interval = 600 end
	local max_points = tonumber(http.formvalue("max_points")) or 300
	if max_points < 20 then max_points = 20 end
	if max_points > 1000 then max_points = 1000 end
	local timeout = tonumber(http.formvalue("timeout")) or 1000
	if timeout < 100 then timeout = 100 end
	if timeout > 10000 then timeout = 10000 end

	uci_set("vfdmon.main", "interval", tostring(interval))
	uci_set("vfdmon.main", "max_points", tostring(max_points))
	uci_set("vfdmon.main", "timeout", tostring(timeout))
	uci_set("vfdmon.main", "items_file", channel_files(1))

	local any_valid = false
	local any_enabled = false
	for i = 1, MAX_CHANNELS do
		local id = "ch" .. i
		local file = channel_files(i)
		local text = http.formvalue(id .. "_items") or ""
		local items = mon.parse_items(text, id)
		local valid = 0
		for _, it in ipairs(items) do if it.key and not it.err then valid = valid + 1 end end
		if valid > 0 then any_valid = true end
		mon.save_items(file, text)

		local name = http.formvalue(id .. "_name")
		if not name or name == "" then name = "通道" .. i end
		local device = http.formvalue(id .. "_device") or ""
		local baud = http.formvalue(id .. "_baud") or "19200"
		local parity = http.formvalue(id .. "_parity") or "EVEN"
		if i == 1 and device == "" then device = "auto" end
		if device ~= "auto" and device ~= "" and not device:match("^/dev/tty[A-Z]+%d+$") then device = "" end
		if i > 1 and device == "" then device = "" end
		local enabled = (http.formvalue(id .. "_enable") == "1") and valid > 0 and device ~= ""
		if enabled then any_enabled = true end
		if not baud:match("^%d+$") then baud = "19200" end
		if parity ~= "NONE" and parity ~= "EVEN" and parity ~= "ODD" then parity = "EVEN" end

		os.execute("uci -q delete vfdmon." .. id .. " >/dev/null 2>&1")
		os.execute("uci -q set vfdmon." .. id .. "=channel")
		uci_set("vfdmon." .. id, "enabled", enabled and "1" or "0")
		uci_set("vfdmon." .. id, "name", name)
		uci_set("vfdmon." .. id, "device", device)
		uci_set("vfdmon." .. id, "baud", baud)
		uci_set("vfdmon." .. id, "parity", parity)
		uci_set("vfdmon." .. id, "databits", "8")
		uci_set("vfdmon." .. id, "stopbits", "1")
		uci_set("vfdmon." .. id, "items_file", file)
	end

	uci_set("vfdmon.main", "enabled", (http.formvalue("enable") == "1" and any_enabled) and "1" or "0")
	os.execute("uci commit vfdmon")

	if uci_get("enabled") == "1" and any_valid then
		os.execute("/etc/init.d/vfdmon restart >/dev/null 2>&1")
	else
		os.execute("/etc/init.d/vfdmon stop >/dev/null 2>&1")
	end
	http.redirect(dispatcher.build_url("admin/network/vfdmon"))
end
