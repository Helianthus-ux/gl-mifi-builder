-- Minimal Modbus RTU master over serial (Lua 5.1 + nixio)
-- Supports FC 0x03 (holding), 0x04 (input), 0x06 (write single),
-- 0x10 (write multiple), 0x41 (write single + save to non-volatile storage, GTAKE/GK820)

local nixio = require "nixio"

local M = {}

-- CRC16-Modbus (poly 0xA001, init 0xFFFF), low byte first; pure Lua (no bit lib needed)
local function bxor16(a, b)
	local r, p = 0, 1
	for _ = 0, 15 do
		local ba, bb = math.floor(a / p) % 2, math.floor(b / p) % 2
		if ba ~= bb then r = r + p end
		p = p * 2
	end
	return r
end

local function crc16(data)
	local crc = 0xFFFF
	for i = 1, #data do
		crc = bxor16(crc, data:byte(i))
		for _ = 1, 8 do
			local lsb = crc % 2
			crc = math.floor(crc / 2)
			if lsb == 1 then crc = bxor16(crc, 0xA001) end
		end
	end
	return crc
end

local function word(v) return string.char(math.floor(v / 256) % 256, v % 256) end
local function u16(hi, lo) return hi * 256 + lo end

local function frame(addr, pdu)
	local body = string.char(addr) .. pdu
	local c = crc16(body)
	return body .. string.char(c % 256, math.floor(c / 256) % 256)
end

local function check_crc(data)
	if #data < 4 then return nil, "short frame" end
	local body = data:sub(1, #data - 2)
	local got = u16(data:byte(#data), data:byte(#data - 1))
	if crc16(body) ~= got then return nil, "CRC mismatch" end
	return true
end

function M.open_serial(dev, baud, parity, databits, stopbits)
	local fd, err = nixio.open(dev, nixio.O_RDWR + nixio.O_NOCTTY + nixio.O_NONBLOCK)
	if not fd then return nil, "cannot open " .. tostring(dev) .. ": " .. tostring(err) end

	local attr = {}
	pcall(function() attr = fd:tcgetattr() or {} end)
	attr.iflag, attr.oflag, attr.lflag, attr.cflag = 0, 0, 0, 0
	attr.baud = tonumber(baud) or 19200
	attr.databits = tonumber(databits) or 8
	attr.parity = (parity or "EVEN"):lower()
	attr.stopbits = tonumber(stopbits) or 1
	attr.min, attr.time = 0, 0

	local ok, serr = fd:tcsetattr(attr)
	if not ok then
		fd:close()
		return nil, "cannot configure " .. tostring(dev) .. ": " .. tostring(serr)
	end
	pcall(function() fd:tcflush() end)
	return fd
end

local function read_exact(fd, n, timeout_ms)
	local buf = ""
	local deadline = nixio.gettime() + (timeout_ms or 1000) / 1000
	while #buf < n do
		local remain = math.floor((deadline - nixio.gettime()) * 1000)
		if remain <= 0 then return nil, "response timeout" end
		local fds = nixio.poll({{ fd = fd, events = nixio.poll_flags("in") }}, remain)
		if not fds or not fds[1] then return nil, "response timeout" end
		local chunk, err = fd:read(n - #buf)
		if not chunk then
			if err == "EAGAIN" or err == 11 then
				-- spurious wakeup, retry until deadline
			else
				return nil, "read error: " .. tostring(err)
			end
		elseif #chunk == 0 then
			return nil, "serial EOF"
		else
			buf = buf .. chunk
		end
	end
	return buf
end

local EXC_MSG = {
	[1] = "非法功能码", [2] = "非法寄存器地址", [3] = "非法数据值",
	[4] = "从站设备故障", [5] = "确认中", [6] = "从站忙",
	[8] = "存储奇偶校验错误", [10] = "网关路径不可用", [11] = "网关目标无响应"
}

-- Exchange one Modbus RTU request; returns true, extra on success or nil, errmsg
local function transact(fd, req, timeout_ms)
	pcall(function() fd:tcflush() end)
	local ok, werr = fd:writeall(req)
	if not ok then return nil, "write error: " .. tostring(werr) end

	local head, err = read_exact(fd, 3, timeout_ms)
	if not head then return nil, err end
	local addr, func, b3 = head:byte(1, 3)

	if func >= 0x80 then
		local tail, terr = read_exact(fd, 2, timeout_ms)
		if not tail then return nil, terr end
		local resp = head .. tail
		local cok, cerr = check_crc(resp)
		if not cok then return nil, cerr end
		local code = b3
		return nil, "从站异常 " .. tostring(code) .. "：" .. (EXC_MSG[code] or "未知错误")
	end

	local need = 5
	if func == 0x03 or func == 0x04 then need = b3 + 2 end
	local tail, terr = read_exact(fd, need, timeout_ms)
	if not tail then return nil, terr end
	local resp = head .. tail
	local cok, cerr = check_crc(resp)
	if not cok then return nil, cerr end
	if addr ~= req:byte(1) then return nil, "站号不匹配" end
	local req_func = req:byte(2)
	-- GTAKE GK820: 0x41 writes and saves to EEPROM; some firmware replies with 0x06
	if func ~= req_func and not (req_func == 0x41 and func == 0x06) then
		return nil, "功能码不匹配"
	end
	return true, resp
end

function M.read_regs(fd, station, reg, qty, timeout_ms, retries)
	local req = frame(station, string.char(0x03) .. word(reg) .. word(qty))
	for attempt = 1, (retries or 1) do
		local ok, resp_or_err = transact(fd, req, timeout_ms or 1000)
		if ok then return true, resp_or_err end
		if attempt == (retries or 1) then return nil, resp_or_err end
	end
end

function M.read_input_regs(fd, station, reg, qty, timeout_ms, retries)
	local req = frame(station, string.char(0x04) .. word(reg) .. word(qty))
	for attempt = 1, (retries or 1) do
		local ok, resp_or_err = transact(fd, req, timeout_ms or 1000)
		if ok then return true, resp_or_err end
		if attempt == (retries or 1) then return nil, resp_or_err end
	end
end

function M.write_reg(fd, station, reg, value, func, timeout_ms, retries)
	local f = tonumber(func) or 0x06
	local pdu
	if f == 0x10 then
		pdu = string.char(0x10) .. word(reg) .. word(1) .. string.char(2) .. word(value)
	elseif f == 0x41 then
		pdu = string.char(0x41) .. word(reg) .. word(value)
	else
		pdu = string.char(0x06) .. word(reg) .. word(value)
	end
	local req = frame(station, pdu)
	for attempt = 1, (retries or 1) do
		local ok, resp_or_err = transact(fd, req, timeout_ms or 1000)
		if ok then return true end
		if attempt == (retries or 1) then return nil, resp_or_err end
	end
end

return M
