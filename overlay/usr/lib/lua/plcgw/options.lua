-- 中文枚举选项词典与 CSV options 列解析（GK820 及通用配方下拉菜单）
local M = {}

M.dicts = {
  DI_FUNC = {
    { val = 0, label = "无功能" },
    { val = 1, label = "正向点动" },
    { val = 2, label = "反向点动" },
    { val = 3, label = "正转运行(FWD)" },
    { val = 4, label = "反转运行(REV)" },
    { val = 5, label = "三线制控制" },
    { val = 6, label = "运行暂停" },
    { val = 7, label = "外部停机" },
    { val = 8, label = "急停" },
    { val = 9, label = "停机+直流制动" },
    { val = 10, label = "直流制动停机" },
    { val = 11, label = "自由停机" },
    { val = 12, label = "端子UP增频" },
    { val = 13, label = "端子DOWN减频" },
    { val = 14, label = "UP/DOWN(含面板键)清零" },
    { val = 15, label = "多段速端子1" },
    { val = 16, label = "多段速端子2" },
    { val = 17, label = "多段速端子3" },
    { val = 18, label = "多段速端子4" },
    { val = 19, label = "加减速时间选择1" },
    { val = 20, label = "加减速时间选择2" },
    { val = 21, label = "禁止加减速(不含斜坡停机)" },
    { val = 22, label = "外部故障输入" },
    { val = 23, label = "故障复位(RESET)" },
    { val = 24, label = "脉冲输入(仅X7/DI)" },
    { val = 25, label = "电机1/2切换" },
    { val = 26, label = "速度/转矩控制切换" },
    { val = 27, label = "运行命令切至面板" },
    { val = 28, label = "运行命令切至端子" },
    { val = 29, label = "运行命令切至通讯" },
    { val = 30, label = "频率给定方式切换" },
    { val = 31, label = "主频率给定切至数字设定b0-02" },
    { val = 32, label = "辅助频率给定切至数字设定b0-04" },
    { val = 33, label = "PID调节方向切换" },
    { val = 34, label = "PID暂停" },
    { val = 35, label = "PID积分暂停" },
    { val = 36, label = "PID参数切换" },
    { val = 37, label = "计数输入" },
    { val = 38, label = "计数清零" },
    { val = 39, label = "定长计数" },
    { val = 40, label = "定长清零" },
    { val = 41, label = "零速箝位使能" },
    { val = 51, label = "位置指令脉冲输入" },
    { val = 52, label = "位置指令方向输入" },
    { val = 53, label = "定位脉冲清零" },
    { val = 54, label = "正向位置偏置使能" },
    { val = 55, label = "反向位置偏置使能" },
    { val = 56, label = "脉冲校正输入" },
    { val = 57, label = "脉冲校正方向" },
    { val = 63, label = "简易PLC暂停" },
    { val = 64, label = "简易PLC禁止" },
    { val = 65, label = "简易PLC停机记忆清零" },
    { val = 66, label = "启动摆动频率" },
    { val = 67, label = "清除摆动频率状态" },
    { val = 68, label = "禁止运行" },
    { val = 69, label = "运行中直流制动" },
    { val = 70, label = "模拟输入曲线切换" },
    { val = 71, label = "位置控制切至禁止" },
    { val = 72, label = "脉冲频率方向给定" },
    { val = 73, label = "模拟量增益切换" },
  },
  DO_FUNC = {
    { val = 0, label = "无输出" },
    { val = 1, label = "变频器欠压" },
    { val = 2, label = "运行准备完成" },
    { val = 3, label = "变频器运行中" },
    { val = 4, label = "0Hz运行(停机无输出)" },
    { val = 5, label = "0Hz运行(停机有输出)" },
    { val = 6, label = "运行方向" },
    { val = 7, label = "频率到达" },
    { val = 8, label = "到达上限频率" },
    { val = 9, label = "到达下限频率" },
    { val = 10, label = "频率高于FDT1" },
    { val = 11, label = "频率高于FDT2" },
    { val = 12, label = "速度受限(转矩控制)" },
    { val = 13, label = "转矩受限(速度控制)" },
    { val = 14, label = "故障输出" },
    { val = 15, label = "告警输出" },
    { val = 16, label = "变频器/电机过载预警" },
    { val = 17, label = "变频器过热预警" },
    { val = 18, label = "零电流检测" },
    { val = 19, label = "X1状态" },
    { val = 20, label = "X2状态" },
    { val = 21, label = "电机1/2指示" },
    { val = 22, label = "设定计数值到达" },
    { val = 23, label = "指定计数值到达" },
    { val = 24, label = "定长到达" },
    { val = 25, label = "连续运行时间到达" },
    { val = 26, label = "累计运行时间到达" },
    { val = 27, label = "制动控制" },
    { val = 28, label = "定位完成" },
    { val = 29, label = "定位接近" },
    { val = 30, label = "PLC单步完成" },
    { val = 31, label = "PLC循环完成" },
    { val = 32, label = "摆动频率到达上下限" },
    { val = 33, label = "设定频率到达上下限" },
  },
  AO_FUNC = {
    { val = 0, label = "无输出" },
    { val = 1, label = "频率给定" },
    { val = 2, label = "输出频率" },
    { val = 3, label = "输出电流" },
    { val = 4, label = "输出转矩" },
    { val = 5, label = "输出电压" },
    { val = 6, label = "输出功率" },
    { val = 7, label = "母线电压" },
    { val = 8, label = "转矩指令" },
    { val = 9, label = "转矩电流" },
    { val = 10, label = "励磁电流" },
    { val = 11, label = "AI1" },
    { val = 12, label = "AI2" },
    { val = 13, label = "AI3" },
    { val = 15, label = "DI" },
    { val = 16, label = "通讯输入百分比" },
    { val = 17, label = "补偿前输出频率" },
    { val = 18, label = "输出电流(相对电机额定)" },
    { val = 19, label = "输出转矩(含方向)" },
    { val = 20, label = "设定转矩(含方向)" },
  },
  PZD_MAP = {
    { val = 0, label = "无" },
    { val = 0x6200, label = "控制命令字" },
    { val = 0x6201, label = "主频率数字设定" },
    { val = 0x6202, label = "辅助频率数字设定" },
    { val = 0x6203, label = "主频率给定" },
    { val = 0x6204, label = "辅助频率给定" },
    { val = 0x6205, label = "多段速频率给定" },
    { val = 0x6206, label = "简易PLC频率给定" },
    { val = 0x6207, label = "PID数字设定(%)" },
    { val = 0x6208, label = "PID反馈(%)" },
    { val = 0x6209, label = "电动转矩限制(%)" },
    { val = 0x620A, label = "制动转矩限制(%)" },
    { val = 0x620E, label = "模拟AO1源设定" },
    { val = 0x620F, label = "模拟EAO源设定" },
    { val = 0x6210, label = "数字DO输出源设定" },
    { val = 0x6211, label = "从站频率设定比例(%)" },
    { val = 0x6212, label = "虚拟端子通讯给定" },
    { val = 0x6213, label = "加速时间1" },
    { val = 0x6214, label = "减速时间1" },
  },
}

local function parse_num(s)
  if not s then return nil end
  s = s:match("^%s*(.-)%s*$")
  if s:sub(1, 2):lower() == "0x" then return tonumber(s:sub(3), 16) end
  return tonumber(s)
end

-- spec: "@DI_FUNC" 或 "0=面板|1=端子|..." -> {{val=..., label=...}, ...}
function M.parse(spec)
  if not spec then return nil end
  spec = tostring(spec):match("^%s*(.-)%s*$")
  if spec == "" then return nil end
  if spec:sub(1, 1) == "@" then return M.dicts[spec:sub(2):upper()] end
  local out = {}
  for item in spec:gmatch("[^|]+") do
    local k, v = item:match("^%s*([^=]+)%s*=%s*(.-)%s*$")
    local n = parse_num(k)
    if n and v and v ~= "" then out[#out + 1] = { val = n, label = v } end
  end
  return #out > 0 and out or nil
end

local function jstr(s)
  return "\"" .. tostring(s):gsub("\\", "\\\\"):gsub("\"", "\\\""):gsub("%c", function(ch) return string.format("\\u%04x", ch:byte()) end) .. "\""
end

-- 输出内置词典的 JSON，供模板内嵌到前端下拉菜单
function M.dicts_json()
  local parts = {}
  for name, items in pairs(M.dicts) do
    local arr = {}
    for _, it in ipairs(items) do
      arr[#arr + 1] = "{\"val\":" .. it.val .. ",\"label\":" .. jstr(it.label) .. "}"
    end
    parts[#parts + 1] = jstr(name) .. ":[" .. table.concat(arr, ",") .. "]"
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

return M
