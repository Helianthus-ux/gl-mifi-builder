-- Serial port discovery for GL-MiFi: avoid the internal 3G/4G modem ports.
-- On GL-MiFi the internal PCIe modem (Quectel EC20/UC20, Huawei ME909s, etc.)
-- exposes ttyUSB0..ttyUSB4; an external USB-serial adapter appears as
-- ttyACM0 or ttyUSB5+.
local M = {}

local MODEM_VENDORS = {
	["05c6"] = true, -- Qualcomm / Quectel
	["12d1"] = true, -- Huawei
	["1199"] = true, -- Sierra Wireless
	["19d2"] = true, -- ZTE
	["1e0e"] = true, -- SIMCom
	["2c7c"] = true, -- Quectel (newer)
}

local function readline(path)
	local f = io.open(path, "r")
	if not f then return nil end
	local s = f:read("*l")
	f:close()
	return s and s:match("^%s*(.-)%s*$") or nil
end

local function realpath(path)
	local h = io.popen("readlink -f " .. path .. " 2>/dev/null")
	if not h then return nil end
	local s = h:read("*l")
	h:close()
	return s
end

-- Read idVendor of the USB device owning this tty from sysfs
local function vendor_of(name)
	local p = realpath("/sys/bus/usb-serial/devices/" .. name)
	if not p then return nil end
	local iface = p:match("(%d+-%d+:%d+%.%d+)")
	if not iface then return nil end
	return readline("/sys/bus/usb/devices/" .. iface .. "/../idVendor")
end

local function is_modem(name, vendor)
	if vendor and MODEM_VENDORS[vendor:lower()] then return true end
	-- GL-MiFi internal modem occupies ttyUSB0..ttyUSB4
	local n = tonumber(name:match("^ttyUSB(%d+)$"))
	if n and n <= 4 then
		local h = io.popen("ls /dev/ttyUSB* 2>/dev/null | wc -l")
		local cnt = h and tonumber(h:read("*l")) or 0
		if h then h:close() end
		if cnt >= 5 then return true end
	end
	return false
end

-- Return ordered list of { name = "/dev/ttyUSB5", modem = false, hint = "..." }
function M.list()
	local found, seen = {}, {}
	local h = io.popen("ls -1 /dev/ttyACM* /dev/ttyUSB* 2>/dev/null")
	if h then
		for path in h:lines() do
			local name = path:match("^/dev/(.+)$")
			if name and not seen[name] then
				seen[name] = true
				local vendor = vendor_of(name)
				local modem = is_modem(name, vendor)
				found[#found + 1] = {
					name = path,
					modem = modem,
					vendor = vendor,
					hint = modem and "内置 4G 模块" or "外接串口"
				}
			end
		end
		h:close()
	end
	table.sort(found, function(a, b) return a.name < b.name end)
	return found
end

-- Pick the best external serial port; returns nil when none is available
function M.pick_default()
	local list = M.list()
	for _, p in ipairs(list) do
		if p.name:match("^/dev/ttyACM") and not p.modem then return p.name end
	end
	for _, p in ipairs(list) do
		if not p.modem then return p.name end
	end
	return nil
end

return M
