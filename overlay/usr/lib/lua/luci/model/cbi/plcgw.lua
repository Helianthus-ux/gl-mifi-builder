local m = Map("plcgw", _("PLC Serial Gateway"),
	_("Forward the USB serial port to a TCP port for PLC debugging. Configure serial parameters to match your PLC, then click Save & Apply."))

local s = m:section(TypedSection, "gateway", _("Gateway Settings"))
s.addremove = false
s.anonymous = true

local en = s:option(Flag, "enabled", _("Enable gateway"))
en.default = "1"

local dev = s:option(Value, "device", _("Serial device"),
	_("Usually /dev/ttyUSB0 for USB-to-serial adapters, or /dev/ttyACM0 for CDC-ACM devices."))
dev.default = "/dev/ttyUSB0"

local baud = s:option(ListValue, "baud", _("Baud rate"))
for _, b in ipairs({ "1200", "2400", "4800", "9600", "19200", "38400", "57600", "115200" }) do
	baud:value(b, b)
end
baud.default = "9600"

local parity = s:option(ListValue, "parity", _("Parity"))
parity:value("NONE", _("None"))
parity:value("EVEN", _("Even"))
parity:value("ODD", _("Odd"))
parity.default = "NONE"

local databits = s:option(ListValue, "databits", _("Data bits"))
databits:value("8", "8")
databits:value("7", "7")
databits.default = "8"

local stopbits = s:option(ListValue, "stopbits", _("Stop bits"))
stopbits:value("1", "1")
stopbits:value("2", "2")
stopbits.default = "1"

local port = s:option(Value, "port", _("TCP port"),
	_("Connect your PC virtual COM port to GL-MiFi IP:this port."))
port.default = "2000"
port.datatype = "range(1,65535)"

local timeout = s:option(Value, "timeout", _("Idle timeout (seconds)"),
	_("0 keeps the connection open indefinitely."))
timeout.default = "0"
timeout.datatype = "uinteger"

return m
