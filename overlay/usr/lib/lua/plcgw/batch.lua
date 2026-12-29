-- Generic Modbus RTU batch parameter downloader (CSV recipe driven)
-- Modes: dry (station probe), compare (read + diff vs CSV), write / selective (write rows)
local mb = require "plcgw.modbus"
local ports = require "plcgw.ports"
local optmod = require "plcgw.options"

local M = {}

local MAX_ROWS = 800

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

-- Single-VFD CSV columns: address,value,scale(optional),func(optional 06|10|41),name(optional),options(optional)
-- options: "0=面板|1=端子|..." or "@DI_FUNC" built-in Chinese option table; drives the web dropdown menu.
-- func=41: write single register AND save to non-volatile storage (GTAKE GK820 etc.)
-- Every row belongs to the one station entered on the page (target_station).
-- A legacy CSV with a leading "station" header is accepted only when all rows share
-- that same station and it matches target_station (prevents mixed-station writes).
-- Returns rows, errs, fatal (fatal=true means nothing should be sent to the device).
function M.parse_csv(text, target_station)
	local station = tonumber(target_station)
	if not station or station < 1 or station > 247 then station = 1 end
	local rows, errs = {}, {}
	local lineno, checked_first, legacy = 0, false, false
	local legacy_stations = {}

	for line in tostring(text or ""):gmatch("[^\r\n]+") do
		lineno = lineno + 1
		local s = line:match("^%s*(.-)%s*$")
		if lineno == 1 then s = s:gsub("^\239\187\191", ""):match("^%s*(.-)%s*$") end
		if s ~= "" and s:sub(1, 1) ~= "#" then
			local cols = {}
			for c in s:gmatch("[^,;\t]+") do
				cols[#cols + 1] = c:match("^%s*(.-)%s*$")
			end
			local c1 = (cols[1] or ""):lower()
			if not checked_first then
				checked_first = true
				if c1 == "station" then legacy = true end
			end
			if c1 == "station" or c1 == "address" then
				-- optional header row
			elseif #rows >= MAX_ROWS then
				errs[#errs + 1] = "第 " .. lineno .. " 行：超过最大 " .. MAX_ROWS .. " 条限制，已忽略"
				break
			else
				local off = legacy and 1 or 0
				local address = parse_num(cols[1 + off])
				local value = parse_num(cols[2 + off])
				local scale = parse_num(cols[3 + off]) or 1
				local func = (cols[4 + off] and tonumber(cols[4 + off], 16)) or 0x06
				local options = optmod.parse(cols[6 + off])
				local row = { line = lineno, station = station, address = address,
					value = value, scale = scale, func = func, name = cols[5 + off] or "",
					options = options }
				if legacy then
					local st = parse_num(cols[1])
					legacy_stations[st or tostring(cols[1])] = true
				end
				if not address or address < 0 or address > 65535 then
					row.err = "寄存器地址须为 0~65535（支持 0x 前缀）"
				elseif not value or not scale or scale <= 0 then
					row.err = "数值或倍率无效"
				elseif func ~= 0x06 and func ~= 0x10 and func ~= 0x41 then
					row.err = "功能码仅支持 06、10 或 41（41=写入并掉电保存）"
				else
					local rv = math.floor(value * scale + 0.5)
					if rv < 0 or rv > 65535 then
						row.err = "换算后寄存器值超出 0~65535"
					elseif options then
						local allowed = false
						for _, o in ipairs(options) do
							if o.val == rv then allowed = true break end
						end
						if allowed then
							row.regval = rv
						else
							row.err = "设定值不在可选参数范围内，请通过网页下拉菜单选择"
						end
					else
						row.regval = rv
					end
				end
				rows[#rows + 1] = row
			end
		end
	end

	local fatal = false
	if legacy then
		local cnt, only = 0, nil
		for k in pairs(legacy_stations) do cnt = cnt + 1; only = k end
		if cnt > 1 then
			fatal = true
			errs[#errs + 1] = "检测到多个站号：本页一次只对一台变频器批量下载参数，请在页面填写目标站号，配方使用 address,value,scale,func,name 格式（不写站号列）。"
		elseif only ~= nil and tonumber(only) ~= station then
			fatal = true
			errs[#errs + 1] = "CSV 中的站号 " .. tostring(only) .. " 与页面目标站号 " .. station .. " 不一致，请确认后重试；本页一次只操作一台变频器。"
		end
	end
	return rows, errs, fatal
end

function M.defaults()
	return {
		station  = "1",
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
			-- GK820 FC 0x03 reads at most 12 registers per request; 12 is safe for standard Modbus too
			while j < #list and list[j + 1] == list[j] + 1 and (list[j] - list[i] + 1) < 12 do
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
			-- Read-only: probe the single target station with FC 0x03, no parameters are written
			local st = tonumber(opts.station) or (rows[1] and rows[1].station) or 1
			local ok, extra = mb.read_regs(fd, st, 0, 1, timeout, retries)
			-- A Modbus exception response still proves the target VFD is alive
			local online = ok or tostring(extra):find("从站异常", 1, true) ~= nil
			res.rows[#res.rows + 1] = { station = st, ok = online and true or false,
				msg = ok and "目标变频器在线（只读探测，未写入）"
					or (online and "目标变频器在线（0x0000 不可读，但设备已响应；未写入）" or tostring(extra)) }
			if online then res.ok_count = 1 else res.fail_count = 1 end
			res.total = 1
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
