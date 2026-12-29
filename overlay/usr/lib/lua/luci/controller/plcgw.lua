module("luci.controller.plcgw", package.seeall)

function index()
	entry({"admin", "plc"}, firstchild(), _("PLC 与变频器调试"), 45)
	entry({"admin", "plc", "plcgw"}, cbi("plcgw"), _("PLC 串口网关"), 10)
end
