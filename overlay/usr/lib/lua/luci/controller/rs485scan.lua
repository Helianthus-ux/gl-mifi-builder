module("luci.controller.rs485scan", package.seeall)

local DIR = "/tmp/vfdscan"
local REQ = DIR .. "/req"
local PROGRESS = DIR .. "/progress"
local RESULT = DIR .. "/result.json"
local PIDFILE = DIR .. "/pid"

function index()
	entry({"admin", "plc", "rs485scan"}, template("rs485scan"), _("RS485 自动扫描"), 30).leaf = true
	entry({"admin", "plc", "rs485scan", "start"}, call("action_start")).leaf = true
	entry({"admin", "plc", "rs485scan", "status"}, call("action_status")).leaf = true
	entry({"admin", "plc", "rs485scan", "stop"}, call("action_stop")).leaf = true
	entry({"admin", "plc", "rs485scan", "apply"}, call("action_apply")).leaf = true
end

local function json_reply(s)
	local http = require "luci.http"
	http.header("Content-Type", "application/json; charset=utf-8")
	http.write(s)
end

local function read_kv(path)
	local t = {}
	local f = io.open(path, "r")
	if not f then return t end
	for line in f:lines() do
		local k, v = line:match("^%s*(%w+)%s*=%s*(.-)%s*$")
		if k then t[k] = v end
	end
	f:close()
	return t
end

local function read_file(path)
	local f = io.open(path, "r")
	if not f then return "" end
	local s = f:read("*a")
	f:close()
	return s or ""
end

local function shquote(s)
	s = tostring(s or ""):gsub("'", "'\\''")
	return "'" .. s .. "'"
end

local function running()
	local f = io.open(PIDFILE, "r")
	if not f then return false end
	local pid = tonumber((f:read("*l") or ""):match("^%d+$"))
	f:close()
	if not pid then return false end
	local h = io.popen("kill -0 " .. pid .. " 2>/dev/null && echo yes")
	local alive = h and h:read("*l") == "yes"
	if h then h:close() end
	return alive
end

function action_start()
	local http = require "luci.http"

	local device = http.formvalue("device") or "auto"
	if device ~= "auto" and not device:match("^/dev/tty[A-Z]+%d+$") then device = "auto" end
	local reg = http.formvalue("probe_reg") or "0"
	reg = reg:gsub("^%s*(.-)%s*$", "%1")
	local address = reg:lower():match("^0x%x+$") and tonumber(reg, 16) or tonumber(reg)
	if not address or address < 0 or address > 65535 then address = 0 end

	os.execute("mkdir -p " .. DIR)
	if running() then
		os.execute("kill $(cat " .. PIDFILE .. ") 2>/dev/null")
	end
	local f = io.open(REQ, "w")
	if f then
		f:write("device=" .. device .. "\nprobe_reg=" .. address .. "\n")
		f:close()
	end
	os.execute("rm -f " .. RESULT .. " " .. PROGRESS)
	local p = io.open(PROGRESS, "w")
	if p then
		p:write("status=running\nphase_text=正在启动扫描…\ndone=0\ntotal=1\ncombo=\nelapsed=0\n")
		p:close()
	end
	os.execute("lua /usr/lib/lua/plcgw/scan.lua </dev/null >/dev/null 2>&1 & echo $! > " .. PIDFILE)
	json_reply('{"ok":true}')
end

function action_status()
	local mon = require "plcgw.monitor"
	local pr = read_kv(PROGRESS)
	local result = read_file(RESULT)
	if result == "" then result = "null" end
	local alive = running() and pr.status == "running"
	local done = tonumber(pr.done) or 0
	local total = tonumber(pr.total) or 1
	if total < 1 then total = 1 end
	local pct = math.floor(done * 100 / total)
	if pct > 99 and alive then pct = 99 end
	if not alive and not result:find('"status":%s*"done"') then
		-- Process died or finished without a result file
		result = '{"status":"done","params":[],"stations":[],"error":"","hint":"扫描进程已结束，未生成结果。","probe_register":0}'
	end
	json_reply(string.format(
		'{"running":%s,"phase_text":%s,"pct":%d,"elapsed":%s,"result":%s}',
		alive and "true" or "false", mon.jstr(pr.phase_text or ""), pct,
		mon.jstr(pr.elapsed or "0"), result))
end

function action_stop()
	local mon = require "plcgw.monitor"
	if running() then
		os.execute("kill $(cat " .. PIDFILE .. ") 2>/dev/null")
	end
	os.execute("/etc/init.d/plcgw stop >/dev/null 2>&1")
	os.execute("[ \"$(uci -q get plcgw.main.enabled)\" = \"1\" ] && /etc/init.d/plcgw start >/dev/null 2>&1")
	os.execute("[ \"$(uci -q get vfdmon.main.enabled)\" = \"1\" ] && /etc/init.d/vfdmon start >/dev/null 2>&1")
	local result = read_file(RESULT)
	if result == "" then
		result = '{"status":"done","params":[],"stations":[],"error":"","hint":"扫描已手动停止，串口服务已恢复。","probe_register":0}'
		local f = io.open(RESULT, "w")
		if f then f:write(result); f:close() end
	end
	json_reply('{"ok":true}')
end

function action_apply()
	local http = require "luci.http"
	local mon = require "plcgw.monitor"
	local baud = http.formvalue("baud") or ""
	local parity = http.formvalue("parity") or ""
	local stopbits = http.formvalue("stopbits") or "1"
	local device = http.formvalue("device") or ""
	local target = http.formvalue("target") or "plcgw"
	if not baud:match("^%d+$") then baud = "19200" end
	if parity ~= "NONE" and parity ~= "EVEN" and parity ~= "ODD" then parity = "EVEN" end
	if stopbits ~= "1" and stopbits ~= "2" then stopbits = "1" end
	local ok = true
	local section
	if target == "ch1" or target == "ch2" then
		section = "vfdmon." .. target
	else
		section = "vfdmon.ch1" -- also sync channel 1 for convenience
		target = "plcgw"
	end
	if target == "plcgw" then
		if device ~= "auto" and not device:match("^/dev/tty[A-Z]+%d+$") then device = "auto" end
		local function setk(sec, k, v) os.execute("uci -q set " .. sec .. "." .. k .. "=" .. shquote(v)) end
		setk("plcgw.main", "baud", baud)
		setk("plcgw.main", "parity", parity)
		setk("plcgw.main", "stopbits", stopbits)
		setk("plcgw.main", "device", device)
		setk("vfdmon.ch1", "baud", baud)
		setk("vfdmon.ch1", "parity", parity)
		setk("vfdmon.ch1", "stopbits", stopbits)
		setk("vfdmon.ch1", "device", device)
		os.execute("uci commit plcgw; uci commit vfdmon")
		os.execute("[ \"$(uci -q get plcgw.main.enabled)\" = \"1\" ] && /etc/init.d/plcgw restart >/dev/null 2>&1")
		os.execute("[ \"$(uci -q get vfdmon.main.enabled)\" = \"1\" ] && /etc/init.d/vfdmon restart >/dev/null 2>&1")
	else
		if device ~= "auto" and not device:match("^/dev/tty[A-Z]+%d+$") then device = "" end
		local function setk(sec, k, v) os.execute("uci -q set " .. sec .. "." .. k .. "=" .. shquote(v)) end
		setk(section, "baud", baud)
		setk(section, "parity", parity)
		setk(section, "stopbits", stopbits)
		setk(section, "device", device)
		os.execute("uci commit vfdmon")
		os.execute("[ \"$(uci -q get vfdmon.main.enabled)\" = \"1\" ] && /etc/init.d/vfdmon restart >/dev/null 2>&1")
	end
	json_reply(string.format('{"ok":%s,"baud":%s,"parity":%s,"stopbits":%s,"device":%s}',
		ok and "true" or "false", mon.jstr(baud), mon.jstr(parity),
		mon.jstr(stopbits), mon.jstr(device)))
end
