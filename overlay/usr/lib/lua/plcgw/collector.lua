-- VFD telemetry collector daemon (read-only Modbus RTU polling)
local nixio = require "nixio"
local mb = require "plcgw.modbus"
local mon = require "plcgw.monitor"

local function uci(key, fallback)
	local h = io.popen("uci -q get vfdmon.main." .. tostring(key) .. " 2>/dev/null")
	if not h then return fallback end
	local v = h:read("*l")
	h:close()
	if v and v ~= "" then return v end
	return fallback
end

local function write_status(msg)
	os.execute("mkdir -p /tmp/vfdmon")
	local f = io.open("/tmp/vfdmon/last_error", "w")
	if f then f:write(tostring(msg or "")); f:close() end
end

local device = uci("device", "/dev/ttyUSB0")
local baud = uci("baud", "19200")
local parity = uci("parity", "EVEN")
local databits = uci("databits", "8")
local stopbits = uci("stopbits", "1")
local interval = tonumber(uci("interval", "5")) or 5
local timeout = tonumber(uci("timeout", "1000")) or 1000
local retries = tonumber(uci("retries", "2")) or 2
local max_points = tonumber(uci("max_points", "300")) or 300
local items_file = uci("items_file", "/etc/vfdmon/items.csv")

if interval < 1 then interval = 1 end
if interval > 600 then interval = 600 end

while true do
	local text, ierr = mon.load_items(items_file)
	if text then
		local items = mon.parse_items(text)
		local fd, serr = mb.open_serial(device, baud, parity, databits, stopbits)
		if fd then
			local samples, errs = {}, {}
			for _, it in ipairs(items) do
				if not it.err and it.key then
					local ok, resp
					if it.func == 0x04 then
						ok, resp = mb.read_input_regs(fd, it.station, it.address, 1, timeout, retries)
					else
						ok, resp = mb.read_regs(fd, it.station, it.address, 1, timeout, retries)
					end
					if ok and resp and #resp >= 5 then
						local raw = resp:byte(4) * 256 + resp:byte(5)
						samples[#samples + 1] = { key = it.key, t = os.time(), v = raw * it.scale }
					else
						errs[#errs + 1] = it.name .. ":" .. tostring(resp)
					end
				end
			end
			fd:close()
			if #samples > 0 then mon.append_samples(samples, max_points) end
			write_status(#errs > 0 and table.concat(errs, "; ") or "")
		else
			write_status(serr)
		end
	else
		write_status(ierr)
	end
	nixio.nanosleep(interval, 0)
end
