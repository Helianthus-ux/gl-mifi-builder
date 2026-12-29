local ports = require "plcgw.ports"
local uci = require "luci.model.uci".cursor()
-- Chaos Calmer 15.05 的 CBI 模型环境未注入全局翻译函数 _，直接返回中文原文
local tr = function(s) return s end

local m = Map("plcgw", tr("PLC 串口网关"),
	tr("将 USB 串口转发到 TCP 端口，用于 PLC 调试。默认 19200 8E1（信捷 XD/XC 系列常用），请按 PLC 实际串口参数设置，然后点击「保存并应用」，无需命令行操作。"))

local s = m:section(TypedSection, "gateway", tr("网关设置"))
s.addremove = false
s.anonymous = true

local en = s:option(Flag, "enabled", tr("启用网关"))
en.default = "1"

local cur_dev = uci:get("plcgw", "main", "device") or "auto"
local dev = s:option(ListValue, "device", tr("串口设备"),
	tr("内置 4G 模块占用 ttyUSB0~ttyUSB4；选「自动选择外接串口」即可跳过它们，也可手动指定实际插入的 USB 转串口设备。信捷 PLC 需配 XVP/DVP 编程线 + USB 转 RS232。"))
dev:value("auto", tr("自动选择外接串口（推荐）"))
local seen = { auto = true }
for _, p in ipairs(ports.list()) do
	if not seen[p.name] then
		seen[p.name] = true
		dev:value(p.name, p.name .. (p.modem and tr("（内置 4G 模块，勿选）") or tr("（外接串口）")))
	end
end
if cur_dev ~= "" and not seen[cur_dev] then dev:value(cur_dev, cur_dev) end
dev.default = "auto"

local baud = s:option(ListValue, "baud", tr("波特率"))
for _, b in ipairs({ "1200", "2400", "4800", "9600", "19200", "38400", "57600", "115200" }) do
	baud:value(b, b)
end
baud.default = "19200"

local parity = s:option(ListValue, "parity", tr("校验位"))
parity:value("NONE", tr("无校验"))
parity:value("EVEN", tr("偶校验"))
parity:value("ODD", tr("奇校验"))
parity.default = "EVEN"

local databits = s:option(ListValue, "databits", tr("数据位"))
databits:value("8", "8")
databits:value("7", "7")
databits.default = "8"

local stopbits = s:option(ListValue, "stopbits", tr("停止位"))
stopbits:value("1", "1")
stopbits:value("2", "2")
stopbits.default = "1"

local port = s:option(Value, "port", tr("TCP 端口"),
	tr("在电脑虚拟串口软件中连接 GL-MiFi 的 IP 与此端口。"))
port.default = "2000"
port.datatype = "range(1,65535)"

local timeout = s:option(Value, "timeout", tr("空闲超时（秒）"),
	tr("0 表示连接永不因空闲而断开。"))
timeout.default = "0"
timeout.datatype = "uinteger"

return m
