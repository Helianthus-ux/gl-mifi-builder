-- Generic Modbus RTU batch parameter downloader (CSV recipe driven)
-- Modes: dry (station probe), compare (read + diff vs CSV), write / selective (write rows)
local mb = require "plcgw.modbus"
local ports = require "plcgw.ports"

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

local function fmt_val(v)
	if not v then return "-" end
	local s = string.format("%.4f", v)
	s = s:gsub("0+$", ""):gsub("%.$", "")
	if s == "-0" then s = "0" end
	return s
end
M.fmt_val = fmt_val

-- CSV columns: station,address,value,scale(optional),func(optional 06|10),name(optional)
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
					value = value, scale = scale, func = func, name = cols[6] or "" }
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
		device   = uci_default("device", "auto"),
		baud     = uci_default("baud", "19200"),
		parity   = uci_default("parity", "EVEN"),
		databits = uci_default("databits", "8"),
		stopbits = uci_default("stopbits", "1"),
		timeout  = "1000",
		retries  = "2",
	}
end

-- "auto" resolves to the external USB-serial port, skipping the internal 4G modem ports
local function resolve_device(dev)
	if not dev or dev == "" or dev == "auto" then return ports.pick_default() end
	return dev
end

local function serial_pause()
	os.execute("/etc/init.d/vfdmon stop >/dev/null 2>&1")
	os.execute("pidof ser2net >/dev/null 2>&1 && /etc/init.d/plcgw stop >/dev/null 2>&1")
end

local function serial_restore()
	os.execute("[ \"$(uci -q get plcgw.main.enabled)\" = \"1\" ] && /etc/init.d/plcgw start >/dev/null 2>&1")
	os.execute("[ \"$(uci -q get vfdmon.main.enabled)\" = \"1\" ] && /etc/init.d/vfdmon start >/dev/null 2>&1")
end

local function open_opts(opts)
	local dev = resolve_device(opts.device)
	if not dev then
		return nil, "未检测到外接串口，请检查 USB 转串口线连接，或在页面手动选择串口设备"
	end
	local fd, err = mb.open_serial(dev, opts.baud, opts.parity, opts.databits, opts.stopbits)
	if not fd then return nil, err end
	local timeout = tonumber(opts.timeout) or 1000
	local retries = tonumber(opts.retries) or 2
	if timeout < 100 then timeout = 100 end
	if retries < 1 then retries = 1 end
	if retries > 5 then retries = 5 end
	return fd, nil, timeout, retries
end

-- Read distinct holding registers; consecutive addresses are merged into one FC 0x03 request.
-- If a merged block fails, fall back to per-address reads so each row gets an exact result.
local function read_unique_regs(fd, targets, timeout, retries)
	local by_station = {}
	for _, t in ipairs(targets) do
		by_station[t.station] = by_station[t.station] or {}
		by_station[t.station][t.address] = true
	end
	local values = {}
	for st, addrs in pairs(by_station) do
		local list = {}
		for a in pairs(addrs) do list[#list + 1] = a end
		table.sort(list)
		local i = 1
		while i <= #list do
			local j = i
			while j < #list and list[j + 1] == list[j] + 1 and (list[j] - list[i] + 1) < 125 do
				j = j + 1
			end
			local start, qty = list[i], j - i + 1
			local ok, resp = mb.read_regs(fd, st, start, qty, timeout, retries)
			if ok then
				local bc = resp:byte(3) or 0
				for k = 0, qty - 1 do
					local pos = 4 + k * 2
					if bc >= (k + 1) * 2 and pos + 1 <= #resp - 2 then
						values[st .. ":" .. (start + k)] = {
							ok = true, val = resp:byte(pos) * 256 + resp:byte(pos + 1)
						}
					end
				end
			else
				for k = i, j do
					local ok1, resp1 = mb.read_regs(fd, st, list[k], 1, timeout, retries)
					if ok1 and #resp1 >= 7 then
						values[st .. ":" .. list[k]] = {
							ok = true, val = resp1:byte(4) * 256 + resp1:byte(5)
						}
					else
						values[st .. ":" .. list[k]] = { ok = false, err = tostring(resp1) }
					end
				end
			end
			i = j + 1
		end
	end
	return values
end

-- Read current parameter values from VFDs and compare against the CSV recipe (read-only)
function M.compare(opts, rows)
	local res = {
		mode = "compare", opts = opts, rows = {}, total = #rows,
		ok_count = 0, fail_count = 0, same_count = 0, diff_count = 0, invalid_count = 0,
	}
	serial_pause()
	local fd, err, timeout, retries = open_opts(opts)
	if not fd then
		res.error = err
	else
		local targets = {}
		for _, r in ipairs(rows) do
			if not r.err then targets[#targets + 1] = { station = r.station, address = r.address } end
		end
		local values = read_unique_regs(fd, targets, timeout, retries)
		for _, r in ipairs(rows) do
			local cur = r.err and nil or values[r.station .. ":" .. r.address]
			if r.err then
				r.status = "invalid"
				r.msg = r.err
				res.invalid_count = res.invalid_count + 1
			elseif not cur or not cur.ok then
				r.status = "error"
				r.msg = cur and cur.err or "读取失败"
				res.fail_count = res.fail_count + 1
			else
				r.cur_regval = cur.val
				r.cur_value = cur.val / r.scale
				if cur.val == r.regval then
					r.status = "same"
					r.msg = "一致，无需写入"
					res.same_count = res.same_count + 1
				else
					r.status = "diff"
					r.msg = "不同，可勾选写入"
					res.diff_count = res.diff_count + 1
				end
				res.ok_count = res.ok_count + 1
			end
			res.rows[#res.rows + 1] = r
		end
		fd:close()
	end
	serial_restore()
	return res
end

function M.run(opts, rows)
	if opts.mode == "compare" then return M.compare(opts, rows) end

	local selected = nil
	if opts.only_lines then
		selected = {}
		for _, ln in ipairs(opts.only_lines) do
			local n = tonumber(ln)
			if n then selected[n] = true end
		end
	end

	local mode = opts.dry_run and "dry" or (selected and "selective" or "write")
	local res = {
		mode = mode,
		opts = opts,
		rows = {},
		total = #rows,
		ok_count = 0,
		fail_count = 0,
		skipped = 0,
	}

	-- Release the serial port held by the collector / transparent gateway while batch running
	serial_pause()
	local fd, err, timeout, retries = open_opts(opts)
	if not fd then
		res.error = err
	else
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
				-- A Modbus exception response still proves the slave is alive
				local online = ok or tostring(extra):find("从站异常", 1, true) ~= nil
				res.rows[#res.rows + 1] = { station = st, ok = online and true or false,
					msg = ok and "从站在线（只读探测，未写入）"
						or (online and "从站在线（0x0000 不可读，但设备已响应；未写入）" or tostring(extra)) }
				if online then res.ok_count = res.ok_count + 1 else res.fail_count = res.fail_count + 1 end
			end
			res.total = #res.rows
		else
			for _, r in ipairs(rows) do
				if selected and not selected[r.line] then
					res.skipped = res.skipped + 1
				else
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
		end
		fd:close()
	end

	serial_restore()
	return res
end

return M
