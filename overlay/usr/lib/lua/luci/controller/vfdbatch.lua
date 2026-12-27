module("luci.controller.vfdbatch", package.seeall)

function index()
	entry({"admin", "network", "vfdbatch"}, template("vfdbatch"), _("变频器批量下载"), 91).leaf = true
	entry({"admin", "network", "vfdbatch", "run"}, call("action_run")).leaf = true
end

function action_run()
	local http = require "luci.http"
	local template = require "luci.template"
	local batch = require "plcgw.batch"

	local defaults = batch.defaults()
	local opts = {
		device   = http.formvalue("device") or defaults.device,
		baud     = http.formvalue("baud") or defaults.baud,
		parity   = http.formvalue("parity") or defaults.parity,
		databits = http.formvalue("databits") or defaults.databits,
		stopbits = http.formvalue("stopbits") or defaults.stopbits,
		timeout  = http.formvalue("timeout") or defaults.timeout,
		retries  = http.formvalue("retries") or defaults.retries,
		dry_run  = (http.formvalue("mode") == "dry"),
	}
	local csv = http.formvalue("csv") or ""
	local rows, parse_errs = batch.parse_csv(csv)
	local result = batch.run(opts, rows)
	result.parse_errs = parse_errs or {}
	result.csv_empty = (csv == "" or #rows == 0)
	template.render("vfdbatch_result", { res = result })
end
