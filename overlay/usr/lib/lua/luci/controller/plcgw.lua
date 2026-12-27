module("luci.controller.plcgw", package.seeall)

function index()
	entry({"admin", "network", "plcgw"}, cbi("plcgw"), _("PLC 串口网关"), 90)
end
