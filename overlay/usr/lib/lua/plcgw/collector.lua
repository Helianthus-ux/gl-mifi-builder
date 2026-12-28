-- Multi-channel VFD telemetry collector daemon (read-only Modbus RTU polling)
local nixio = require "nixio"
local mb = require "plcgw.modbus"
local mon = require "plcgw.monitor"
local ports = require "plcgw.ports"

-- Parse `uci -q show vfdmon` into sections[name][key] without depending on luci.model.uci
local function load_uci()
	local sections = {}
	local h = io.popen("uci -q show vfdmon 2>/dev/null")
	if h then
		for line in h:lines() do
			local sec, typ = line:match("^vfdmon%.([%w_]+)=([%w_]+)$")
			if sec then
				sections[sec] = sections[sec] or {}
				sections[sec]._type = typ
			else
				local s, k, v = line:match("^vfdmon%.([%w_]+)%.([%w_]+)='(.-)'$")
				if s then
					sections[s] = sections[s] or {}
					sections[s][k] = v
				end
			end
		end
		h:close()
	end
	return sections
end

local function write_status(msg)
	os.execute("mkdir -p /tmp/vfdmon")
	local f = io.open("/tmp/vfdmon/last_error", "w")
	if f then f:write(tostring(msg or "")); f:close() end
end

local sections = load_uci()
local main = sections.main or {}

local interval = tonumber(main.interval) or 5
local timeout = tonumber(main.timeout) or 1000
local retries = tonumber(main.retries) or 2
local max_points = tonumber(main.max_points) or 300
if interval < 1 then interval = 1 end
if interval > 600 then interval = 600 end

-- Collect enabled channel sections, ordered by numeric suffix (ch1, ch2, ...)
local channels = {}
for name, cfg in pairs(sections) do
	if cfg._type == "channel" and cfg.enabled == "1" then
		local idx = tonumber(name:match("^ch(%d+)$"))
		if idx then channels[#channels + 1] = { idx = idx, name = name, cfg = cfg } end
	end
end
table.sort(channels, function(a, b) return a.idx < b.idx end)

-- Backward compatibility: legacy single-channel config under vfdmon.main
if #channels == 0 and main.enabled == "1" then
	channels[1] = {
		idx = 1, name = "ch1",
		cfg = { device = main.device, baud = main.baud, parity = main.parity,
			databits = main.databits, stopbits = main.stopbits,
			items_file = main.items_file, name = "通道1" }
	}
end

for _, ch in ipairs(channels) do
	ch.cfg.items_file = ch.cfg.items_file or "/etc/vfdmon/items.csv"
	ch.cfg.device = ch.cfg.device or "/dev/ttyUSB0"
	ch.cfg.baud = ch.cfg.baud or "19200"
	ch.cfg.parity = ch.cfg.parity or "EVEN"
	ch.label = ch.cfg.name or ("通道" .. ch.idx)
end

while true do
	local samples, errs = {}, {}
	for _, ch in ipairs(channels) do
		local text, ierr = mon.load_items(ch.cfg.items_file)
		if text then
			local items = mon.parse_items(text, ch.name)
			for _, it in ipairs(items) do
				if it.err then
					errs[#errs + 1] = ch.label .. ":" .. it.name .. ":" .. it.err
				end
				it.channel_name = ch.label
			end
			local dev = ch.cfg.device
			if not dev or dev == "" or dev == "auto" then dev = ports.pick_default() end
			local fd, serr
			if dev then
				fd, serr = mb.open_serial(dev, ch.cfg.baud,
					ch.cfg.parity, ch.cfg.databits or "8", ch.cfg.stopbits or "1")
			else
				serr = "未检测到外接 USB 串口（已自动排除内置 4G 模块端口）"
			end
			if fd then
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
							errs[#errs + 1] = ch.label .. ":" .. it.name .. ":" .. tostring(resp)
						end
					end
				end
				fd:close()
			else
				errs[#errs + 1] = ch.label .. ":" .. tostring(serr)
			end
		else
			errs[#errs + 1] = ch.label .. ":" .. tostring(ierr)
		end
	end
	if #samples > 0 then mon.append_samples(samples, max_points) end
	write_status(#errs > 0 and table.concat(errs, "; ") or "")
	nixio.nanosleep(interval, 0)
end
