module("luci.controller.vfdmon", package.seeall)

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

local function uci_set(key, val)
	os.execute("uci -q set vfdmon.main." .. key .. "=" .. val)
end

function action_data()
	local http = require "luci.http"
	local mon = require "plcgw.monitor"

	local items_file = uci_get("items_file")
	if items_file == "" then items_file = "/etc/vfdmon/items.csv" end
	local text = mon.load_items(items_file) or ""
	local items = mon.parse_items(text)
	local hist = mon.read_history()
	local errf = io.open("/tmp/vfdmon/last_error", "r")
	local last_err = errf and errf:read("*a") or ""
	if errf then errf:close() end
	last_err = last_err:gsub("[\r\n]+", " ")

	local payload = string.format(
		'{"enabled":%s,"interval":%s,"now":%d,"last_error":%s,"series":%s}',
		uci_get("enabled") == "1" and "true" or "false",
		tostring(tonumber(uci_get("interval")) or 5),
		os.time(),
		mon.jstr(last_err),
		mon.series_json(items, hist)
	)
	http.header("Content-Type", "application/json; charset=utf-8")
	http.write(payload)
end

function action_apply()
	local http = require "luci.http"
	local dispatcher = require "luci.dispatcher"
	local mon = require "plcgw.monitor"

	local items_file = uci_get("items_file")
	if items_file == "" then items_file = "/etc/vfdmon/items.csv" end
	local text = http.formvalue("items") or ""
	local items, errs = mon.parse_items(text)
	local valid = 0
	for _, it in ipairs(items) do if it.key and not it.err then valid = valid + 1 end end

	if valid > 0 then
		mon.save_items(items_file, text)
	end

	local interval = tonumber(http.formvalue("interval")) or 5
	if interval < 1 then interval = 1 end
	if interval > 600 then interval = 600 end
	local max_points = tonumber(http.formvalue("max_points")) or 300
	if max_points < 20 then max_points = 20 end
	if max_points > 1000 then max_points = 1000 end

	local baud = http.formvalue("baud") or "19200"
	local parity = http.formvalue("parity") or "EVEN"
	local device = http.formvalue("device") or "/dev/ttyUSB0"
	local timeout = tonumber(http.formvalue("timeout")) or 1000
	local enable = (http.formvalue("enable") == "1") and valid > 0

	uci_set("enabled", enable and "1" or "0")
	uci_set("interval", tostring(interval))
	uci_set("max_points", tostring(max_points))
	uci_set("baud", baud)
	uci_set("parity", parity)
	uci_set("device", device)
	uci_set("timeout", tostring(timeout))
	os.execute("uci commit vfdmon")

	if enable then
		os.execute("/etc/init.d/vfdmon restart >/dev/null 2>&1")
	else
		os.execute("/etc/init.d/vfdmon stop >/dev/null 2>&1")
	end
	http.redirect(dispatcher.build_url("admin/network/vfdmon"))
end
