-- VFD telemetry: multi-channel item recipe parsing and history storage
local M = {}

local HISTORY = "/tmp/vfdmon/history.csv"
local TMP_HISTORY = "/tmp/vfdmon/history.csv.tmp"

local function parse_num(s)
	if not s then return nil end
	s = s:match("^%s*(.-)%s*$")
	if s:sub(1, 2):lower() == "0x" then return tonumber(s:sub(3), 16) end
	return tonumber(s)
end

-- CSV: station,address,scale,unit,name,func(03|04)
-- channel: optional channel id (e.g. "ch1"); prefixed into series key so
-- multiple serial buses can monitor the same station/register independently.
function M.parse_items(text, channel)
	local items, errs = {}, {}
	local lineno = 0
	local chan = (channel and channel ~= "") and tostring(channel) or ""
	for line in tostring(text or ""):gmatch("[^\r\n]+") do
		lineno = lineno + 1
		local s = line:gsub("^\239\187\191", ""):match("^%s*(.-)%s*$")
		if s ~= "" and s:sub(1, 1) ~= "#" then
			local cols = {}
			for c in s:gmatch("[^,;\t]+") do
				cols[#cols + 1] = c:match("^%s*(.-)%s*$")
			end
			if cols[1] and cols[1]:lower() == "station"
				and cols[2] and cols[2]:lower() == "address" then
				-- header row (may appear after comments or a UTF-8 BOM)
			else
				if #items >= 40 then
					errs[#errs + 1] = "第 " .. lineno .. " 行：单通道超过最多 40 个采集项，已忽略"
					break
				end
				local st = parse_num(cols[1])
				local addr = parse_num(cols[2])
				local scale = parse_num(cols[3]) or 1
				local unit = cols[4] or ""
				local name = cols[5] or ("S" .. tostring(cols[1]) .. ":" .. tostring(cols[2]))
				local func = (cols[6] and tonumber(cols[6], 16)) or 0x03
				local item = { station = st, address = addr, scale = scale,
					unit = unit, name = name, func = func, line = lineno,
					channel = chan }
				if not st or st < 1 or st > 247 then
					item.err = "站号须为 1~247"
				elseif not addr or addr < 0 or addr > 65535 then
					item.err = "寄存器地址须为 0~65535"
				elseif not scale or scale <= 0 then
					item.err = "倍率无效"
				elseif func ~= 0x03 and func ~= 0x04 then
					item.err = "功能码仅支持 03 或 04"
				else
					local base = string.format("%d_%04X_%02X", st, addr, func)
					item.key = chan ~= "" and (chan .. "_" .. base) or base
				end
				items[#items + 1] = item
			end
		end
	end
	return items, errs
end

function M.load_items(path)
	local f = io.open(path, "r")
	if not f then return nil, "cannot read " .. tostring(path) end
	local text = f:read("*a")
	f:close()
	return text
end

function M.save_items(path, text)
	local dir = path:match("^(.*)/[^/]+$")
	if dir then os.execute("mkdir -p " .. dir) end
	local f, err = io.open(path, "w")
	if not f then return nil, err end
	f:write(text)
	f:close()
	return true
end

function M.read_history()
	local bykey = {}
	local f = io.open(HISTORY, "r")
	if f then
		for line in f:lines() do
			local ts, key, val = line:match("^(%d+),([^,]+),([-%d%.eE]+)")
			if ts and key and val then
				bykey[key] = bykey[key] or {}
				bykey[key][#bykey[key] + 1] = { t = tonumber(ts), v = tonumber(val) }
			end
		end
		f:close()
	end
	return bykey
end

function M.append_samples(samples, max_points)
	os.execute("mkdir -p /tmp/vfdmon")
	local bykey = M.read_history()
	for _, s in ipairs(samples or {}) do
		bykey[s.key] = bykey[s.key] or {}
		bykey[s.key][#bykey[s.key] + 1] = { t = s.t, v = s.v }
	end
	local limit = tonumber(max_points) or 300
	if limit < 20 then limit = 20 end
	if limit > 1000 then limit = 1000 end

	local f, err = io.open(TMP_HISTORY, "w")
	if not f then return nil, err end
	for key, arr in pairs(bykey) do
		local start = math.max(1, #arr - limit + 1)
		for i = start, #arr do
			f:write(string.format("%d,%s,%.5f\n", arr[i].t, key, arr[i].v))
		end
	end
	f:close()
	os.rename(TMP_HISTORY, HISTORY)
	return true
end

local function jstr(s)
	s = tostring(s or ""):gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n")
	return '"' .. s .. '"'
end
M.jstr = jstr

-- Produce a compact JSON payload for the offline browser chart
function M.series_json(items, history)
	local series, keys = {}, {}
	for _, it in ipairs(items or {}) do
		if it.key and not it.err and not keys[it.key] then
			keys[it.key] = true
			local pts = history[it.key] or {}
			local arr = {}
			for _, p in ipairs(pts) do
				arr[#arr + 1] = string.format("[%d,%.5f]", p.t, p.v)
			end
			series[#series + 1] = string.format(
				'{"key":%s,"name":%s,"unit":%s,"station":%d,"address":"0x%04X","func":"%02X","channel":%s,"channel_name":%s,"points":[%s]}',
				jstr(it.key), jstr(it.name), jstr(it.unit), it.station, it.address, it.func,
				jstr(it.channel or ""), jstr(it.channel_name or ""),
				table.concat(arr, ","))
		end
	end
	return table.concat(series, ",")
end

function M.to_json(items, history)
	return '{"series":[' .. M.series_json(items, history) .. ']}'
end

return M
