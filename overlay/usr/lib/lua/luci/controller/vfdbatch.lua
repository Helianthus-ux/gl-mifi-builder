module("luci.controller.vfdbatch", package.seeall)

function index()
	entry({"admin", "plc", "vfdbatch"}, template("vfdbatch"), _("变频器参数批量下载"), 20).leaf = true
	entry({"admin", "plc", "vfdbatch", "run"}, call("action_run")).leaf = true
	entry({"admin", "plc", "vfdbatch", "recipe"}, call("action_recipe")).leaf = true
end

-- Built-in GK820 recipes packed in /etc/gk820: ?name=common (11 rows) or ?name=full (484 rows)
function action_recipe()
	local http = require "luci.http"
	local name = http.formvalue("name") or "common"
	local file = (name == "full") and "/etc/gk820/gk820-full-recipe.csv" or "/etc/gk820/gk820-recipe.csv"
	local f = io.open(file, "r")
	http.prepare_content("text/plain; charset=utf-8")
	if not f then
		http.write("")
		return
	end
	local data = f:read("*a")
	f:close()
	http.write(data or "")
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
	local station = tonumber(http.formvalue("station")) or tonumber(defaults.station) or 1
	if station < 1 or station > 247 then station = 1 end
	local opts = {
		station  = station,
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
	local rows, parse_errs, fatal = batch.parse_csv(csv, station)

	local result
	if fatal then
		result = {
			mode = "error", opts = opts, rows = {}, total = #rows,
			ok_count = 0, fail_count = 0, same_count = 0, diff_count = 0,
			invalid_count = 0, skipped = 0, fatal = true,
			error = "配方校验未通过：已停止执行，未向变频器发送或写入任何参数。",
		}
	elseif mode == "compare" then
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
