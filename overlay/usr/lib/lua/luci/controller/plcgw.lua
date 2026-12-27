module("luci.controller.plcgw", package.seeall)

function index()
	entry({"admin", "network", "plcgw"}, cbi("plcgw"), _("PLC Serial Gateway"), 90)
end
