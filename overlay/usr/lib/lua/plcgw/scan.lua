-- Background RS485 / Modbus RTU auto-scanner (read-only, FC 0x03 only)
-- Started from LuCI: Network -> RS485 Auto Scan
-- Writes progress and final JSON to /tmp/vfdscan (tmpfs, no flash wear)
local nixio = require "nixio"
local mb = require "plcgw.modbus"
local ports = require "plcgw.ports"
local mon = require "plcgw.monitor"

local DIR = "/tmp/vfdscan"
local REQ = DIR .. "/req"
local PROGRESS = DIR .. "/progress"
local RESULT = DIR .. "/result.json"
local START_TS = nixio.gettime()
local MAX_SECONDS = 90
local PROBE_REG = 0

-- Ordered by how commonly VFDs use them
-- GTAKE GK820 factory default: 9600 8-N-2 (9600/NONE/2 stopbits)
local COMBOS = {
	{ baud = "19200", parity = "EVEN", stopbits = "1" },
	{ baud = "9600",  parity = "NONE", stopbits = "2" },
	{ baud = "9600",  parity = "EVEN", stopbits = "1" },
	{ baud = "9600",  parity = "NONE", stopbits = "1" },
	{ baud = "19200", parity = "NONE", stopbits = "1" },
	{ baud = "38400", parity = "NONE", stopbits = "1" },
	{ baud = "38400", parity = "EVEN", stopbits = "1" },
	{ baud = "115200", parity = "NONE", stopbits = "1" },
	{ baud = "115200", parity = "EVEN", stopbits = "1" },
	{ baud = "57600", parity = "NONE", stopbits = "1" },
	{ baud = "57600", parity = "EVEN", stopbits = "1" },
	{ baud = "4800",  parity = "NONE", stopbits = "2" },
	{ baud = "4800",  parity = "NONE", stopbits = "1" },
	{ baud = "4800",  parity = "EVEN", stopbits = "1" },
	{ baud = "9600",  parity = "ODD",  stopbits = "1" },
	{ baud = "19200", parity = "ODD",  stopbits = "1" },
	{ baud = "38400", parity = "ODD",  stopbits = "1" },
	{ baud = "115200", parity = "ODD", stopbits = "1" },
}
local QUICK_STATIONS = { 1, 2, 3, 4, 5, 6, 7, 8 }

local function atomic_write(path, data)
	local tmp = path .. ".tmp"
	local f = io.open(tmp, "w")
	if not f then return end
	f:write(data)
	f:close()
	os.rename(tmp, path)
end

local function read_req(key, fallback)
	local f = io.open(REQ, "r")
	if not f then return fallback end
	local v
	for line in f:lines() do
		local k, val = line:match("^%s*(%w+)%s*=%s*(.-)%s*$")
		if k == key then v = val break end
	end
	f:close()
	return (v and v ~= "") and v or fallback
end

local function progress(phase_text, done, total, combo)
	atomic_write(PROGRESS, string.format(
		"status=running\nphase_text=%s\ndone=%d\ntotal=%d\ncombo=%s\nelapsed=%d\n",
		phase_text or "", done or 0, total or 0, combo or "",
		math.floor(nixio.gettime() - START_TS)))
end

local function jstr(s)
	return mon.jstr(s)
end

local function save_result(status, params, stations, err, hint, extra)
	local p = {}
	for _, c in ipairs(params or {}) do
		p[#p + 1] = string.format('{"baud":%s,"parity":%s,"stopbits":%s}',
			jstr(c.baud), jstr(c.parity), jstr(c.stopbits or "1"))
	end
	local st = {}
	for _, s in ipairs(stations or {}) do
		st[#st + 1] = string.format(
			'{"station":%d,"baud":%s,"parity":%s,"stopbits":%s,"register":%s,"raw":%s,"value":%s,"note":%s}',
			s.station, jstr(s.baud), jstr(s.parity), jstr(s.stopbits or "1"), jstr(s.register),
			s.raw and tostring(s.raw) or "null",
			s.value and string.format("%.3f", s.value) or "null",
			jstr(s.note))
	end
	local json = string.format(
		'{"status":%s,"elapsed":%d,"params":[%s],"stations":[%s],"error":%s,"hint":%s,"probe_register":%d%s}',
		jstr(status), math.floor(nixio.gettime() - START_TS),
		table.concat(p, ","), table.concat(st, ","),
		jstr(err or ""), jstr(hint or ""), PROBE_REG, extra or "")
	atomic_write(RESULT, json)
	atomic_write(PROGRESS, string.format("status=%s\nphase_text=%s\ndone=1\ntotal=1\ncombo=\nelapsed=%d\n",
		status, status == "done" and "扫描完成" or "扫描已停止",
		math.floor(nixio.gettime() - START_TS)))
end

-- A valid Modbus response OR a Modbus exception (0x01..0x0F) proves the
-- station is online with the current serial parameters.
local function is_online(ok, extra)
	if ok then return true, "在线" end
	local msg = tostring(extra or "")
	if msg:find("从站异常", 1, true) then return true, msg end
	return false, msg
end

local function serial_timeout(baud)
	local b = tonumber(baud) or 19200
	if b <= 4800 then return 180 end
	if b <= 9600 then return 140 end
	if b <= 19200 then return 100 end
	if b <= 38400 then return 90 end
	return 70
end

local function restore_services()
	os.execute("/etc/init.d/plcgw stop >/dev/null 2>&1")
	os.execute("[ \"$(uci -q get plcgw.main.enabled)\" = \"1\" ] && /etc/init.d/plcgw start >/dev/null 2>&1")
	os.execute("[ \"$(uci -q get vfdmon.main.enabled)\" = \"1\" ] && /etc/init.d/vfdmon start >/dev/null 2>&1")
end

local function main()
	os.execute("mkdir -p " .. DIR)
	local dev = read_req("device", "auto")
	local probe_reg = tonumber(read_req("probe_reg", "0")) or 0
	PROBE_REG = probe_reg
	if dev == "auto" or dev == "" then dev = ports.pick_default() end
	if not dev or dev == "" then
		save_result("done", {}, {}, "未检测到外接 USB 串口",
			"请先插入 USB 转 RS485 线；GL-MiFi 内置 4G 模块端口已自动排除。",
			',"device":null')
		return
	end

	-- Release the serial port held by transparent gateway / telemetry collector
	os.execute("/etc/init.d/vfdmon stop >/dev/null 2>&1")
	os.execute("pidof ser2net >/dev/null 2>&1 && /etc/init.d/plcgw stop >/dev/null 2>&1")

	local matched, stations = {}, {}
	local reg_str = string.format("0x%04X", probe_reg)
	local quick_total = #COMBOS * #QUICK_STATIONS
	local done = 0

	-- Phase 1: identify baud + parity using common station numbers
	for _, combo in ipairs(COMBOS) do
		if nixio.gettime() - START_TS > MAX_SECONDS then break end
		local sb = combo.stopbits or "1"
		local fd = mb.open_serial(dev, combo.baud, combo.parity, "8", sb)
		local label = combo.baud .. " " .. combo.parity .. " / " .. sb .. "停止位"
		if fd then
			local hit = 0
			for _, st in ipairs(QUICK_STATIONS) do
				done = done + 1
				if done % 4 == 0 then
					progress("正在识别串口参数：" .. label, done, quick_total, label)
				end
				local ok, extra = mb.read_regs(fd, st, probe_reg, 1,
					serial_timeout(combo.baud), 1)
				local online, note = is_online(ok, extra)
				if online then
					hit = hit + 1
					matched[#matched + 1] = combo
					local raw, val = nil, nil
					if ok and type(extra) == "string" and #extra >= 5 then
						raw = extra:byte(4) * 256 + extra:byte(5)
						val = raw
					end
					stations[#stations + 1] = {
						station = st, baud = combo.baud, parity = combo.parity,
						stopbits = sb, register = reg_str, raw = raw, value = val, note = note
					}
				end
			end
			fd:close()
			if hit > 0 then
				-- Found the bus parameters; avoid trying remaining combinations
				break
			end
		else
			done = done + #QUICK_STATIONS
			progress("串口打开失败：" .. label, done, quick_total, label)
		end
	end

	-- Phase 2: scan all stations 1..247 with the matched parameters
	local scanned = {}
	for _, s in ipairs(stations) do scanned[s.station] = true end
	if #matched > 0 then
		local combo = matched[1]
		local sb = combo.stopbits or "1"
		local t = serial_timeout(combo.baud)
		local fd = mb.open_serial(dev, combo.baud, combo.parity, "8", sb)
		if fd then
			local total = 247 - #scanned
			local cnt = 0
			for st = 1, 247 do
				if nixio.gettime() - START_TS > MAX_SECONDS then break end
				if not scanned[st] then
					cnt = cnt + 1
					if cnt % 5 == 0 then
						progress("正在扫描从站：" .. combo.baud .. " " .. combo.parity ..
							" / " .. sb .. "停止位（已扫 " .. cnt .. "/" .. total .. "）",
							done + cnt, done + total, combo.baud .. " " .. combo.parity)
					end
					local ok, extra = mb.read_regs(fd, st, probe_reg, 1, t, 1)
					local online, note = is_online(ok, extra)
					if online then
						local raw, val = nil, nil
						if ok and type(extra) == "string" and #extra >= 5 then
							raw = extra:byte(4) * 256 + extra:byte(5)
							val = raw
						end
						stations[#stations + 1] = {
							station = st, baud = combo.baud, parity = combo.parity,
							stopbits = sb, register = reg_str, raw = raw, value = val, note = note
						}
					end
				end
			end
			fd:close()
		end
	end

	table.sort(stations, function(a, b) return a.station < b.station end)
	restore_services()

	local err, hint = "", ""
	if #matched == 0 then
		hint = "未发现标准 Modbus RTU 从站。请检查 RS485 A/B 是否接对、两端 120Ω 终端电阻、共地，以及变频器是否使用标准 Modbus RTU 协议。"
	elseif #stations == 0 then
		hint = "已识别串口参数但未找到在线从站。"
	else
		hint = "共发现 " .. #stations .. " 个在线从站；扫描仅使用只读 0x03 探测，未写入任何参数。寄存器地址与倍率仍须按变频器手册填写。"
	end
	save_result("done", matched, stations, err, hint,
		string.format(',"device":%s', jstr(dev)))
end

local ok, err = pcall(main)
if not ok then
	restore_services()
	save_result("done", {}, {}, tostring(err), "扫描异常终止，已恢复串口服务。", "")
end
