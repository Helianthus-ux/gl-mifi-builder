-- Generic Modbus RTU batch parameter downloader (CSV recipe driven)
local mb = require "plcgw.modbus"

local M = {}

local MAX_ROWS = 200

local function uci_default(key, fallback)
	local h = io.popen("uci -q get plcgw.main." .. tostring(key) .. " 2>/dev/null")
	if not h then return fallback end
	local v = h:read("*l")
	h:close()
	if v and v ~= "" then return v end
	return fallback
end

local function parse_num(s)
	if not s then return nil end
	s = s:match("^%s*(.-)%s*$")
	if s:sub(1, 2):lower() == "0x" then return tonumber(s:sub(3), 16) end
	return tonumber(s)
end

-- CSV columns: station,address,value,scale(optional),func(optional 06|10)
-- '#' starts a comment line; a header line beginning with "station" is skipped
function M.parse_csv(text)
	local rows, errs = {}, {}
	local lineno, seen_first = 0, false
	for line in tostring(text or ""):gmatch("[^\r\n]+") do
		lineno = lineno + 1
		local s = line:match("^%s*(.-)%s*$")
		if s ~= "" and s:sub(1, 1) ~= "#" then
			local cols = {}
			for c in s:gmatch("[^,;\t]+") do
				cols[#cols + 1] = c:match("^%s*(.-)%s*$")
			end
			if not seen_first and cols[1] and cols[1]:lower() == "station" then
				seen_first = true -- optional header row
			else
				seen_first = true
				if #rows >= MAX_ROWS then
					errs[#errs + 1] = "第 " .. lineno .. " 行：超过最大 " .. MAX_ROWS .. " 条限制，已忽略"
					break
				end
				local station = parse_num(cols[1])
				local address = parse_num(cols[2])
				local value = parse_num(cols[3])
				local scale = parse_num(cols[4]) or 1
				local func = (cols[5] and tonumber(cols[5], 16)) or 0x06
				local row = { line = lineno, station = station, address = address,
					value = value, scale = scale, func = func }
				if not station or station < 1 or station > 247 then
					row.err = "站号须为 1~247"
				elseif not address or address < 0 or address > 65535 then
					row.err = "寄存器地址须为 0~65535（支持 0x 前缀）"
				elseif not value or not scale or scale <= 0 then
					row.err = "数值或倍率无效"
				elseif func ~= 0x06 and func ~= 0x10 then
					row.err = "功能码仅支持 06 或 10"
				else
					local rv = math.floor(value * scale + 0.5)
					if rv < 0 or rv > 65535 then
						row.err = "换算后寄存器值超出 0~65535"
					else
						row.regval = rv
					end
				end
				rows[#rows + 1] = row
			end
		end
	end
	return rows, errs
end

function M.defaults()
	return {
		device   = uci_default("device", "/dev/ttyUSB0"),
		baud     = uci_default("baud", "19200"),
		parity   = uci_default("parity", "EVEN"),
		databits = uci_default("databits", "8"),
		stopbits = uci_default("stopbits", "1"),
		timeout  = "1000",
		retries  = "2",
	}
end

function M.run(opts, rows)
	local res = {
		mode = opts.dry_run and "dry" or "write",
		opts = opts,
		rows = {},
		total = #rows,
		ok_count = 0,
		fail_count = 0,
	}

	-- Release the serial port held by the collector / transparent gateway while batch running
	os.execute("/etc/init.d/vfdmon stop >/dev/null 2>&1")
	os.execute("pidof ser2net >/dev/null 2>&1 && /etc/init.d/plcgw stop >/dev/null 2>&1")

	local fd, err = mb.open_serial(opts.device, opts.baud, opts.parity, opts.databits, opts.stopbits)
	if not fd then
		res.error = err
	else
		local timeout = tonumber(opts.timeout) or 1000
		local retries = tonumber(opts.retries) or 2
		if timeout < 100 then timeout = 100 end
		if retries < 1 then retries = 1 end
		if retries > 5 then retries = 5 end

		if opts.dry_run then
			-- Read-only: probe unique stations with FC 0x03, no parameters are written
			local seen, stations = {}, {}
			for _, r in ipairs(rows) do
				if not r.err and not seen[r.station] then
					seen[r.station] = true
					stations[#stations + 1] = r.station
				end
			end
			for _, st in ipairs(stations) do
				local ok, extra = mb.read_regs(fd, st, 0, 1, timeout, retries)
				res.rows[#res.rows + 1] = { station = st, ok = ok and true or false,
					msg = ok and "从站在线（只读探测，未写入）" or tostring(extra) }
				if ok then res.ok_count = res.ok_count + 1 else res.fail_count = res.fail_count + 1 end
			end
			res.total = #res.rows
		else
			for _, r in ipairs(rows) do
				local ok, extra
				if r.err then
					ok, extra = false, r.err
				else
					ok, extra = mb.write_reg(fd, r.station, r.address, r.regval, r.func, timeout, retries)
				end
				r.ok = ok and true or false
				r.msg = ok and ("写入成功 (0x" .. string.format("%04X", r.regval) .. ")")
					or tostring(extra)
				res.rows[#res.rows + 1] = r
				if r.ok then res.ok_count = res.ok_count + 1 else res.fail_count = res.fail_count + 1 end
			end
		end
		fd:close()
	end

	-- Restore transparent gateway if enabled in UCI
	os.execute("[ \"$(uci -q get plcgw.main.enabled)\" = \"1\" ] && /etc/init.d/plcgw start >/dev/null 2>&1")
	os.execute("[ \"$(uci -q get vfdmon.main.enabled)\" = \"1\" ] && /etc/init.d/vfdmon start >/dev/null 2>&1")

	return res
end

return M
