module("luci.controller.vfdbatch", package.seeall)

function index()
	entry({"admin", "network", "vfdbatch"}, template("vfdbatch"), _("变频器批量下载"), 91).leaf = true
	entry({"admin", "network", "vfdbatch", "run"}, call("action_run")).leaf = true
end

-- Collect checked row numbers from the hidden list, with checkbox fallback
local function selected_lines()
	local http = require "luci.http"
	local out = {}
	local raw = http.formvalue("sel_list") or ""
	for n in tostring(raw):gmatch("%d+") do
		out[#out + 1] = tonumber(n)
	end
	if #out == 0 then
		local ok, data = pcall(http.formdata)
		if ok and type(data) == "table" then
			for k, v in pairs(data) do
				local ln = tostring(k):match("^sel_(%d+)$")
				if ln and tostring(v) == "1" then out[#out + 1] = tonumber(ln) end
			end
		end
	end
	return out
end

function action_run()
	local http = require "luci.http"
	local template = require "luci.template"
	local batch = require "plcgw.batch"

	local defaults = batch.defaults()
	local mode = http.formvalue("mode") or "write"
	local opts = {
		device   = http.formvalue("device") or defaults.device,
		baud     = http.formvalue("baud") or defaults.baud,
		parity   = http.formvalue("parity") or defaults.parity,
		databits = http.formvalue("databits") or defaults.databits,
		stopbits = http.formvalue("stopbits") or defaults.stopbits,
		timeout  = http.formvalue("timeout") or defaults.timeout,
		retries  = http.formvalue("retries") or defaults.retries,
		mode     = mode,
		dry_run  = (mode == "dry"),
	}
	local csv = http.formvalue("csv") or ""
	local rows, parse_errs = batch.parse_csv(csv)

	local result
	if mode == "compare" then
		result = batch.compare(opts, rows)
	else
		if mode == "selective" then opts.only_lines = selected_lines() end
		result = batch.run(opts, rows)
	end
	result.parse_errs = parse_errs or {}
	result.csv_empty = (csv == "" or #rows == 0)
	result.csv = csv
	template.render("vfdbatch_result", { res = result })
end
