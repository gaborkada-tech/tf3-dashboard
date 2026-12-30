--[[----------------------------------------------------------------------------
bg_ops.lua —— 引擎适配层（唯一直接碰 api.* 的业务文件）

把"布局内核算出来的新 modules 表"变成一次真正的车站重建：
  读 conComp.params → 深拷贝 → 换掉 modules → createProposalReplaceConstruction
  → 玩家确认 → sendCommand

设计原则
  · 所有 api 调用都包 pcall，失败只记日志不抛异常（GUI 里抛异常会打断界面）；
  · 只做"通道"的事，布局算术全在 bg_layout.lua；
  · 提供 plan() / apply() 两个入口，便于"先预览再执行"。

★ 已知不确定点（M0 要在游戏里确认，已就地标注 [待验证]）
  · createProposalReplaceConstruction / makeWorldBuildProposalCmd 的参数顺序
  · 车站轨道的模块名形态：::/trainstation_<resName with ::→__>.street_template
  · 模块条的 .name 是否能被 moduleRep/streetTemplateRep 解析
------------------------------------------------------------------------------]]

local layout = require "/bg_editor/bg_layout.lua"
local mathutil = require "/bg_editor/bg_math.lua"

local M = {}

M.VERSION = "0.8.0"

-- ===== 学到的"确切宽度上限" ==================================================
--
-- 车站的可用横向范围 = 引擎给它建的槽位范围，而槽位末端 = min(硬上限, 占用末端+1) ——
-- 所以从槽位**推不出**硬上限（车站还很窄时只能看到"占用末端+1"）。
-- 但事后校验一旦真的观测到"丢列"，那时的槽位末端就是**硬上限**本身。
-- 这里按 construction 文件名缓存下来，之后就能做**精确**预判（不再需要事后回滚）。
local learnedLimits = {}      -- [fileName] = { iMin = , iMax = }
M.learnedLimits = learnedLimits

-- ===== 日志 ==================================================================
--
-- ★★ 2026-10-12：日志必须"全局去重 + 限流"，这是玩家报「严重游戏卡顿」的两个主因之一 ★★
--
-- 实测（游戏日志 `crash_dump/stdout.txt`，rev 62）：一次悬浮测试里每个日志点各刷了
-- **417 条**（`pickColumn` / `locateColumn` / `站房占用列` / `车站范围` / `条目形态`×2 /
-- `getRebuildParams` 全部 417），同一秒内 200+ 行。原因是两层的：
--   ① 旧 `logOnce` 只和**上一条**比（`if key == lastLogKey`）——我们的日志点有 9 个、
--      交替出现 ⇒ 同一个键每帧都会"重新出现" ⇒ 等于**完全没有去重**；
--   ② 悬浮（onHover）是**每帧**调用的，这些日志点在每帧路径上。
-- 而引擎的 `debugPrint` 是**同步**写日志 ⇒ 60fps 下 ~540 行/秒把主线程拖住 ⇒ 明显掉帧。
--
-- 修法：
--   ① `logOnce` 改成**真正的"每个键 + 每段相同文案只打一次"**（表去重，见下）；
--   ② `log` 再加一道**令牌桶**（每秒最多 LOG_BUDGET 行）兜底 ——
--      将来任何新加的日志点都不可能再把帧率拖垮，越限只记丢弃条数。

--- 把参数拼成一行（`[ASE] a b c`）。空实现会让 `select("#", ...)` 的语义丢失，
--- 所以这里统一出口，log / logOnce 共用。
local function compose(...)
	local parts = { "[ASE]" }
	for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
	return table.concat(parts, " ")
end

local function rawPrint(msg)
	if debugPrint then debugPrint(msg) end
end

--- 每秒最多打多少行（正常游戏远低于此；越限说明有日志点在每帧路径上）。
local LOG_BUDGET = 20
local logBudget = LOG_BUDGET
local logBudgetAt = os.clock()
local logDropped = 0

--- 额度检查。返回 true = 这一行可以打。
--   ★ 一个"溢出提示"用 rawPrint 直接打，不走本函数（否则自己把自己限掉）。
local function logAllowed()
	local now = os.clock()
	if now - logBudgetAt >= 1 then
		local dropped = logDropped
		logBudget, logBudgetAt, logDropped = LOG_BUDGET, now, 0
		if dropped > 0 then
			rawPrint(string.format(
				"[ASE] （上 1 秒丢弃 %d 条日志 —— 正常游戏不该出现，出现即说明有日志点刷屏，请把日志发我）",
				dropped))
		end
	end
	if logBudget <= 0 then
		logDropped = logDropped + 1
		return false
	end
	logBudget = logBudget - 1
	return true
end

local function log(...)
	local msg = compose(...)
	if not logAllowed() then return end
	rawPrint(msg)
end
M.log = log

--- 同一条消息（键 **且** 文案都相同）只打一次。
--   ★ 旧实现只和"上一条"比，多个日志点交替时形同虚设（实测一次悬浮刷 417 行）。
--   ★ 键里已带可变部分（列号 / 车站名 / 条目形态 / 范围），所以"情况变了"仍会各打一次；
--     这里再叠一层**文案比较**，防止"键相同但文案变了"被吞掉（例如提示文字随悬浮列变化）。
--   ⚠️ 被限流跳过时**不记账**，等下一秒额度恢复还会补打（诊断信息不丢）。
--
--   ★★ 2026-10-12 rev 69 实测订正（重要）：**文案必须是"稳定量"** ★★
--   上面那条"文案比较"有个致命用法陷阱 —— 只要文案里放了**每帧都在变**的值
--   （鼠标坐标 / 距离 / 世界坐标 / 图标高度 z），同一个键的文案就**永远不重复**
--   ⇒ 去重完全失效 ⇒ 每帧一条。
--   实测铁证（rev 68 游戏日志）：
--     · `locateColumn: i=5 j=-1 slotId=6404990 (光标 1839.7,1545.6, 距 5.31 m)`
--       紧接着同 i=5 又来一条 `(光标 1833.4,1546.1, 距 11.55 m)` —— 光标一直在动；
--     · `[ASE] （上 1 秒丢弃 88 条日志 …）` / `（丢弃 86 条）` 反复出现 ⇒ 令牌桶被吃光
--       ⇒ **真正的诊断（`onSelect: replace`、`pickColumn:`）全被丢弃**，
--         排查替换落点错误时拿不到第一手证据。
--   ⇒ 规则：`logOnce` 的**键**放"可变维度"（列号 / 模式 / 车站），
--     **文案**里只放"该维度内的常量"。要打坐标这类瞬时量请用 `M.logAlways` 并自带限流。
local loggedOnce = {}
function M.logOnce(key, ...)
	if key == nil then return end
	local msg = compose(...)
	local k = tostring(key) .. "\0" .. msg
	if loggedOnce[k] then return end
	if not logAllowed() then return end
	loggedOnce[k] = true
	rawPrint(msg)
end

--- ★★ 重要回执通道（rev 69 新增）：**不受令牌桶限制**，但自带每秒上限 + 去重。
--
--   用途：玩家**每一次点击**（`onSelect`）都必须留痕。这类事件一秒钟最多几次，
--   不可能拖慢帧率；而它恰恰是"替换落点错了"这种问题的第一手证据。
--   （rev 68 就是因为普通通道被悬浮刷屏吃光，导致**替换路径一条日志都没有**，
--     无法判断"是 mode 传错、还是列号传错"。）
--
--   防滥用：每秒 `ALWAYS_BUDGET` 条封顶 —— 万一将来有人把它放进每帧路径，
--   最坏也只是每秒 8 行（不会拖帧），并且会在日志里明说被截断了。
local ALWAYS_BUDGET = 8
local alwaysPerSec, alwaysAt, alwaysDropped = ALWAYS_BUDGET, os.clock(), 0
local loggedAlways = {}

function M.logAlways(key, ...)
	if key == nil then return end
	local msg = compose(...)
	local k = tostring(key) .. "\0" .. msg
	if loggedAlways[k] then return end
	local now = os.clock()
	if now - alwaysAt >= 1 then
		local dropped = alwaysDropped
		alwaysPerSec, alwaysAt, alwaysDropped = ALWAYS_BUDGET, now, 0
		if dropped > 0 then
			rawPrint(string.format("[ASE] （重要回执通道上 1 秒丢弃 %d 条）", dropped))
		end
	end
	if alwaysPerSec <= 0 then
		alwaysDropped = alwaysDropped + 1
		return
	end
	alwaysPerSec = alwaysPerSec - 1
	loggedAlways[k] = true
	rawPrint(msg)
end

--- 诊断：把一张 modules 表的「条目键集合 → 数量」记一次（内容不变则只记一次）。
--   引擎契约 = { name, variant }；缺 variant 会让模块建造器（C++ 的 lua::Table::Get）崩溃。
function M.logEntryShapes(label, modules)
	local shapes, total = layout.entryShapes(modules)
	local parts = {}
	for sig, n in pairs(shapes) do parts[#parts + 1] = sig .. " x" .. n end
	table.sort(parts)
	M.logOnce("shapes-" .. label .. "-" .. table.concat(parts, "|"),
		string.format("[ASE] 条目形态 %s: 共 %d 条 | %s", label, total, table.concat(parts, " ; ")))
end

-- ★ rev 87：报错必须带**调用点**，且**同一处错误只报一次**。
--
--   为什么（2026-10-15 实测现场）：
--     · 旧实现只打 `tostring(err)`，而 Lua 消息里的行号是 `pcall` **自己那一行**
--       （= 本函数体内固定的一行）⇒ 游戏日志里 2000+ 条
--       `bg_ops.lua:174: Error decoding argument #2: …` **全部指向同一行**，等于没定位；
--     · 而且这条报错落在 `onHover`（每帧）路径上 ⇒ 令牌桶被打光
--       （日志里反复出现「上 1 秒丢弃 N 条」）⇒ 玩家点击的关键回执反而被丢掉。
--   ⇒ 现在：① `debug.getinfo(2)` 取调用者的 `short_src:currentline`；
--          ② 走 `logOnce`（键 = 调用点 + 去掉数字后的错误文本）⇒ 同一处错误全天只报一次，
--             但错误文本形态一变（换了一种错）就还会再报一次，不会掩盖新问题。
--     引擎若不提供 `debug` 库，整套自动降级成"调用点 = ?"（不会崩、不会中断调用链）。
local function safe(fn, ...)
	local ok, a, b, c = pcall(fn, ...)
	if not ok then
		local where = "?"
		pcall(function()
			local info = debug.getinfo(2, "Sl")
			if type(info) == "table" then
				where = tostring(info.short_src or info.source or "?")
					.. ":" .. tostring(info.currentline or "?")
			end
		end)
		local msg = tostring(a)
		local key = "safe@" .. where .. "#" .. (msg:gsub("%d+", "#"):sub(1, 120))
		M.logOnce(key, "api 调用失败 @" .. where .. ":", msg)
		return nil, nil, nil
	end
	return a, b, c
end

-- ===== 工具：表的浅拷贝（保留原表，绝不就地改引擎数据） ======================

local function shallowCopy(t)
	local o = {}
	for k, v in pairs(t) do o[k] = v end
	return o
end
M.shallowCopy = shallowCopy

-- ===== 车站识别 ==============================================================

--- 实体是否有效（静默，不写日志）。
--   `filter` 会被引擎拿各种实体反复调用，其中不乏已失效的 ⇒ 直接用 safe() 会刷出
--   上万行 "[ASE] api 调用失败: Invalid entity"（实测 16542 行）。
local function isValidEntity(entity)
	if entity == nil then return false end
	local ok, exists = pcall(api.engine.entityExists, entity)
	return ok and exists == true
end
M.isValidEntity = isValidEntity

--- 判断某个 construction 是不是"可编辑的模块化车站"
--
-- ★ 判据是【能力】，不是文件名 —— 这是通用化的关键：
--     有 CONSTRUCTION 组件 + params.modules 是一张非空的槽位表
--     + 至少有 1 个能被布局内核解码的模块（防止误选编码完全不同的建筑）
--
--   于是"凡是布局由模块网格驱动的车站"都自动支持，包括：
--     · 原版 modular_station
--     · 「更大的车站」这类「复制原版脚本 + 改参数」的车站 mod
--     · 任何复用/派生原版 modular_station 网格规则的第三方车站 mod
--   不支持的情况（会在 onHover 直接提示"请指向模块化车站"）：
--     · 不走模块网格的车站（例如自带隧道逻辑的地下车站，它没有 params.modules）
--     · 自创了一套完全不同的 slotId 编码的车站（解码不出任何格子）
function M.isEditableStation(entity)
	if not isValidEntity(entity) then return false end
	local ok, con = pcall(api.engine.getComponent, entity, api.type.ComponentType.CONSTRUCTION)
	if not ok or con == nil then return false end
	local params = con.params
	if type(params) ~= "table" or type(params.modules) ~= "table" then return false end
	local cells = layout.read(params.modules)
	return #cells > 0
end

--- 把"实体 id"或"建筑组件表"统一成**组件表**（拿不到 ⇒ nil）。**纯归一化，无副作用**。
--
-- ★ rev 86 修 bug：本文件里 stationLimits / stationWidthLimit / widenCheck 这几个
--   "以 con 为入参"的函数，**两个调用点递进来的东西根本不是一回事**：
--     · 工具脚本的 onHover —— 手上只有 `resolveStation()` 的返回值，
--       而 `resolveStation` = `toConstructionEntity()` = **实体 id（数字或实体句柄）**
--       （`bg_editor_tool.script.lua:213` 的注释就写着"con 是实体 id（数字），不是组件表"）；
--     · `planWiden` —— 手上是 `api.engine.getComponent(...)` 拿到的**组件表**。
--   早先 onHover 把实体 id 直接喂给 `stationWidthLimit` ⇒ `con.slots` 对非表取字段 ⇒ 抛错
--   ⇒ 被 onHover 的 pcall 吞掉 ⇒ **宽版工具的悬浮提示永远停在"请指向车站"、
--     用户要求的那条红色拒绝提示永远不会出现**（症状隐蔽：不闪退、只是永远不给提示）。
--   ⇒ 统一在这里归一化，调用方**表 / 实体 id 都能传**，从根上消掉这类错配。
--
-- ★★ rev 89 修 **P0 回归**（用户实测，2026-10-15）：**"已经是组件"这种情况必须先认出来** ★★
--
--   现象（用户回归测试报的两条，其实是**同一个根因**）：
--     · 「插入/替换」工具悬浮在**已达宽度上限**的车站上不再变红、点击也不再被拦
--       （用户："以前有这个限制，现在没了"）；
--     · 「宽度上限修改」工具在"目标 < 当前宽度"时**照样执行**，把超出宽度的部分丢掉
--       （用户："这不符合需求"）。
--
--   根因：rev 86 给 `stationLimits` / `stationWidthLimit` / `widenCheck` 各加了
--   `con = M.conOf(con)`，而旧判据是"`type(x) == "table"` ⇒ 原样返回"。但**引擎在
--   GUI 侧递来的组件对象并不是普通 table**（`type()` 不是 "table"）⇒ 掉进第二分支
--   `getComponent(组件, CONSTRUCTION)` ⇒ 拿不到东西 ⇒ **conOf 返回 nil**。于是：
--     ① `stationLimits` 恒返回 `(nil, nil)` ⇒ `spec.slotIMax = nil`
--        ⇒ `checkRange` 的右边界判据**整段跳过**（悬浮不再变红 = 用户报的现象 2）；
--     ② `verifyAfterApply` 里的 `stationLimits` 也恒为 nil ⇒ "软越界 → 事后校验 →
--        学到硬上限 → 之后直接拦"这条链**永远不会启动**（日志铁证：rev 88 那一版
--        `事后校验` 一条都没有，而 `车站范围: 槽位 i∈[nil,nil]` 每次悬浮都打）；
--     ③ `widenCheck` 里 `con` 变 nil ⇒ `need` 恒等于 9 ⇒ **任何 ≥9 格的目标都被放行**
--        （用户报的现象 1）。离线单测全绿 —— 因为单测塞的是普通表，恰好走对了分支，
--        这个 bug **只在游戏里**显形。
--
--   ⇒ 判据改成"**先认组件对象，再谈实体 → 组件**"：
--       实体 id（数字）/ 实体句柄上没有 `params` / `slots` / `fileName` 这些字段，
--       引擎递来的组件上一定有（模块化车站至少 `slots` 存在）。
--       ⚠️ 探测必须包 pcall：对"数字/句柄"取字段会抛错。
--   四种入参（实体 id / 实体句柄 / 组件对象 / 离线单测的普通表）**全都能吃**。
function M.conOf(x)
	if x == nil then return nil end
	-- ① 普通表：历史上就是"组件表"（离线单测 + 早期实现）⇒ 原样返回，行为不退化的底线
	if type(x) == "table" then return x end
	-- ② 数字 = 实体 id（`resolveStation` 返回的就是它）⇒ 查组件
	if type(x) == "number" then
		if api == nil or api.engine == nil or api.type == nil then return nil end
		return safe(api.engine.getComponent, x, api.type.ComponentType.CONSTRUCTION)
	end
	-- ③ 其余（引擎组件 / 实体句柄，都是 userdata 一类）：
	--    先看它**像不像组件**，像就原样返回 —— 这是 rev 89 修的那条 P0。
	local looksLikeComponent = false
	pcall(function()
		if x.params ~= nil or x.slots ~= nil or x.fileName ~= nil then
			looksLikeComponent = true
		end
	end)
	if looksLikeComponent then return x end
	if api == nil or api.engine == nil or api.type == nil then return nil end
	return safe(api.engine.getComponent, x, api.type.ComponentType.CONSTRUCTION)
end

--- ★★ rev 89：**归一化失败时绝不"吞掉"调用方已经拿到的东西** ★★
--
--   `conOf` 一旦返回 nil（例如引擎某天换了组件形态），旧写法 `con = M.conOf(con)`
--   会把**本来可用的组件**直接覆盖成 nil ⇒ 功能静默消失（P0 回归就是这么发生的、
--   而且离线全绿）。现在统一走这个"温和归一化"：
--       归一化成功 ⇒ 用归一化的结果；
--       归一化失败 ⇒ **保留原值**（除非原值是数字 —— 那是解不出来的实体 id，
--                              对它取字段会抛错，只能放弃）。
--   @return 可用的 con，或 nil（表示"这个入参真的用不了"）
function M.normalizeCon(x)
	local c = M.conOf(x)
	if c ~= nil then return c end
	if x == nil then return nil end
	if type(x) == "number" then return nil end     -- 实体 id 解不出 ⇒ 放弃（绝不硬索引）
	return x
end

--- 读车站的**可用横向范围**（= 引擎给它建的槽位范围）。
--
-- ★ 这就是"车站宽度上限"的真身（2026-10-07 实测）：
--   原版 modular_station.script.lua 里 `backwardDist = 8 / forwardDist = 15`，
--   槽位循环 `for i = -backwardDist, forwardDist + 1` ⇒ 槽位只存在于 i ∈ [-8, 16]。
--   推到范围外的列**没有槽位**，引擎就把那些模块**静默丢掉** ——
--   玩家看到的症状就是"替换成货运站台后，最右侧（i 最大端）那一列消失了"。
--   槽位是"某格有模块、或相邻格有模块"才生成的，所以：
--        当前槽位末端 = min(硬上限, 当前占用末端 + 1)
--        ⇒ 槽位末端 > 占用末端：还有富余，可以增长
--        ⇒ 槽位末端 == 占用末端：已到硬上限，再增长必被丢 ⇒ 必须拦下
--   （内核 checkRange 用的就是这个判据，因此对任意车站 mod 都成立。）
--   @param con 组件表**或**实体 id（见 M.conOf）
function M.stationLimits(con)
	con = M.normalizeCon(con)          -- ★ rev 89：温和归一化（失败时保留原值，见其注释）
	if con == nil or type(con.slots) ~= "table" then return nil, nil end
	local lo, hi = nil, nil
	for _, slot in ipairs(con.slots) do
		local d = layout.decode(slot.id)
		if d ~= nil and d.i ~= nil and d.kind ~= "building" and d.kind ~= "unknown" then
			if lo == nil or d.i < lo then lo = d.i end
			if hi == nil or d.i > hi then hi = d.i end
		end
	end
	return lo, hi
end

--- ★ 站房条目**实际占用的列** i（升序、去重）—— 只统计"参数里真的放了站房"的列。
--
-- 为什么需要它（2026-10-08，用户实测反馈）：
--   站房族的 id **无法反推 i**（四种子族 id 空间重叠；通过式主站房甚至是
--   `mainBuildingSlotId + 10*k + offset`，id 里根本不含 i）⇒ 以前只能用
--   "插入点 <= 0 就把全部站房条目删掉"这种粗判；主站房在左侧、插入点在它右边时会被误删。
--
-- ⚠️ 第一版（v0.32.0）图省事，把**所有站房槽位**的列都算进来 —— 结果错得更离谱：
--   原版 modular_station.script.lua 的 "HEAD SLOTS" 段会沿**每一列**为
--   `rail_building_size*` 建站房槽位（只要该列附近有模块）⇒ 算出来是 [-3..10] 这种
--   "每一列都是站房"，于是又变成"总是删"。
--   ⇒ 正解：拿**参数里真的存在的**站房 id（params.modules）去和槽位 id 求交集，
--     只有真正放了站房的那些列才算数。
--
-- 列的来源仍是**槽位变换**（原版 addSlot 写的是 `(i*platformWidth + offset, j*platformLength, 0)`，
-- 主站房锚在 `mainBuildingPosition = vec3.new(-10, 0, 0)` ⇒ i=-2）；
-- 但**筛选条件**改为"这个槽位 id 在 params.modules 里存在"。
--
-- @param modules 可选：车站的 params.modules（给了才做"真放了站房"的筛选）
-- @return 升序数组；拿不到任何**已放置**站房时返回空表（调用方退回旧启发式）
function M.buildingColumns(con, modules)
	local out, seen = {}, {}
	if con == nil or type(con.slots) ~= "table" or mathutil == nil then return out end

	-- 先收集"参数里真的存在的站房条目 id"（没有它就不敢下结论 ⇒ 返回空表）
	local placed = nil
	if type(modules) == "table" then
		placed = {}
		for id in pairs(modules) do
			local d = layout.decode(id)
			if d ~= nil and d.kind == "building" then placed[id] = true end
		end
		if next(placed) == nil then
			-- 参数里一个站房条目都没有 ⇒ 不存在"会不会被顶到"的问题
			M.logOnce("bcols-none-" .. tostring(con.fileName), "站房占用列: []（参数里没有站房条目）")
			return out
		end
	end

	local W = mathutil.PLATFORM_WIDTH or 5
	local hit = 0
	for _, slot in ipairs(con.slots) do
		local d = layout.decode(slot.id)
		if d ~= nil and d.kind == "building" then
			if placed == nil or placed[slot.id] then
				local lx = mathutil.mat4Translation(slot.transf)
				if lx ~= nil then
					local i = math.floor(lx / W + 0.5)
					if not seen[i] then seen[i] = true; out[#out + 1] = i end
					hit = hit + 1
				end
			end
		end
	end
	table.sort(out)
	return out
end

--- 从光标下的实体拿到 construction 实体（可能是 station / stationGroup / construction）
function M.toConstructionEntity(entity)
	if not isValidEntity(entity) then return nil end
	local ok, con = pcall(api.engine.getComponent, entity, api.type.ComponentType.CONSTRUCTION)
	if ok and con ~= nil then
		return entity
	end
	local sys = api.engine.system and api.engine.system.streetConnectorSystem
	if sys then
		local ok2, st = pcall(api.engine.getComponent, entity, api.type.ComponentType.STATION)
		if ok2 and st ~= nil then
			local e = safe(sys.getConstructionEntityForStation, entity)
			if e then return e end
		end
		local ok3, sg = pcall(api.engine.getComponent, entity, api.type.ComponentType.STATION_GROUP)
		if ok3 and sg ~= nil and type(sg.stations) == "table" then
			-- ★ 遍历**全部**子车站（旧代码只看 stations[1] —— 车站组可能有多个子结构，
			--   悬浮站台/站房时命中的可能是别的子结构）
			local first = nil
			for _, st2 in pairs(sg.stations) do
				local e = safe(sys.getConstructionEntityForSubconstruction, st2)
				if e then
					if M.isEditableStation(e) then return e end
					first = first or e
				end
			end
			if first then return first end
		end
	end
	-- 诊断：解析失败但实体带着车站族组件 ⇒ 值得记一条（别的实体如民房不记，避免刷屏）
	if sys then
		local has = function(ct)
			local okc, c = pcall(api.engine.getComponent, entity, ct)
			return okc and c ~= nil
		end
		if has(api.type.ComponentType.STATION) or has(api.type.ComponentType.STATION_GROUP) then
			M.logOnce("resolve-fail-" .. tostring(entity), string.format(
				"toConstructionEntity 失败: entity=%s（带 STATION/STATION_GROUP 组件但兜底未解析出 construction）",
				tostring(entity)))
		end
	end
	return nil
end

--- 光标世界坐标（原始 Vec3f；拿不到返回 nil）。悬浮兜底 / 碰撞预检共用。
function M.cursorPos()
	local ok, v = pcall(function()
		if api.gui == nil or api.gui.mouse == nil then return nil end
		if not api.gui.mouse.hasTerrainPosition() then return nil end
		return api.gui.mouse.getTerrainPosition()
	end)
	if ok then return v end
	return nil
end

--- 逗号分隔的键名列表（诊断用）
--  ⚠️ 必须定义在**所有使用者之前**：Lua 的 local 只在声明点之后可见；若在
--  声明前引用，会变成全局 nil ⇒ "attempt to call global 'keyList' (a nil value)"
--  （2026-10-08 实测踩过：某函数在 309 行、keyList 原本在 383 行）。
local function keyList(t)
	if type(t) ~= "table" then return "<" .. type(t) .. ">" end
	local ks = {}
	for k in pairs(t) do ks[#ks + 1] = tostring(k) end
	table.sort(ks)
	return table.concat(ks, ",")
end
M.keyList = keyList

--- ★ 引擎拒绝记录（E8 碰撞提示的一部分）：
--   我们的内核只看得见 params.modules，看不见站外建筑 / 外部轨道连接 ——
--   这类冲突引擎会在执行提案时拒绝（success=false），表现为"点了没反应"。
--   记下被拒的**车站实体**与引擎给的原因文本；成功执行后清除。
--  ⚠️ 这段必须放在 apply() **之前**（Lua local 作用域；本项目已踩过两次）。

--- 从命令回调的 cmdData 里挖出引擎的拒绝原因文本。
--  TF3 取证：`cmdData.resultProposalData` 是 userdata，其中 `errorState.messages`
--  可读（成功时为 table[] + critical=false）。
local function extractRejectReason(cmdData)
	if cmdData == nil then return nil, "cmdData=nil" end
	local pd = nil
	pcall(function() pd = cmdData.resultProposalData end)
	if pd == nil then return nil, "resultProposalData=nil" end
	local es = nil
	pcall(function() es = pd.errorState end)
	local msgs = nil
	pcall(function() msgs = (es ~= nil) and (es.messages or es.errors) or nil end)
	local txt = nil
	if type(msgs) == "table" and #msgs > 0 then
		local parts = {}
		for i = 1, math.min(#msgs, 3) do parts[#parts + 1] = tostring(msgs[i]) end
		txt = table.concat(parts, "；")
	end
	return txt, M.describeObj(pd)
end

--- ★ 拒绝标记的生命周期（v0.29.0 重写，用户反馈"不该按 2 秒自动变绿"）：
--   判据 = **鼠标是否连续悬浮在同一列**，而不是"距离失败过了多久"：
--     · 悬浮在车站上时 onHover 每帧都调用 ⇒ 间隔 ~16ms；鼠标一离开，调用就中断；
--     · 回到车站的那一次调用间隔会明显变大 ⇒ 判定"离开过" ⇒ 清除拒绝标记（恢复绿色）；
--     · 换了列（i 变了）也算"移开过" ⇒ 清除。
--   ⇒ 鼠标停着不动：红**一直保持**（不再自己变绿）；移开再回来：立刻变绿。
local lastReject = {}          -- [entity] = { i = atI, text = 原因 }
local REJECT_GAP = 0.35        -- 两次 onHover 间隔超过它 ⇒ 认为鼠标离开过（秒）
local hoverState = { entity = nil, i = nil, at = nil }

local function nowSec()
	local ok, t = pcall(function() return os.clock() end)
	if ok and type(t) == "number" then return t end
	return nil
end

--- 每次 onHover 开头调用。检测"离开过当前列/车站"并清除拒绝标记。
function M.noteHover(entity, atI)
	local now = nowSec()
	local moved = (hoverState.entity ~= entity) or (hoverState.i ~= atI)
	local gapBig = false
	if now ~= nil and hoverState.at ~= nil then
		gapBig = (now - hoverState.at) > REJECT_GAP
	end
	if moved or gapBig then
		if hoverState.entity ~= nil then lastReject[tostring(hoverState.entity)] = nil end
		if entity ~= nil then lastReject[tostring(entity)] = nil end
	end
	M.logOnce("clock-" .. tostring(now ~= nil),
		"计时源: os.clock " .. (now ~= nil and "可用（用间隔判据）" or "不可用（退化为按列变化判据）"))
	hoverState = { entity = entity, i = atI, at = now }
end

--- @return 原因文本（也许是 ""）或 nil（没有有效记录）
function M.rejectReason(entity, atI)
	local rec = lastReject[tostring(entity)]
	if type(rec) ~= "table" then return nil end
	if atI ~= nil and rec.i ~= nil and rec.i ~= atI then return nil end
	return rec.text or ""
end

--- 记录一次引擎拒绝（apply 失败时调用）
local function markRejected(entity, atI, text)
	if entity == nil then return end
	lastReject[tostring(entity)] = { i = atI, text = text }
end

--- ★ 播放建造音效（用户需求）：成功 = 放置音效；被引擎拒绝 = 指定音效。
--  游戏音效在 gui.zip 里（取证）：gui/construction/sound/tool/build.wav（=ConstructionSFX.ConfirmBuild）、
--  gui/construction/sound/build/module.wav（模块放置，成功用）。
--  ★ 失败音效按用户指定为 **gui/guidesystem/sound/guide_0.wav**
--    （用户给的 `::/gui/construction/guidesystem/…` 不存在；gui.zip 里真实位置是
--     `gui/guidesystem/sound/guide_0.wav`，其全局表名为 `Guide`〔guidesystem_sfx.gres.lua〕）。
--  ★★ rev 79（用户需求）：**移除工具**改播游戏里"铲除轨道"的音效 ★★
--   取证（gui.zip 内）：`gui/construction/sound/buildoze_track.builder_audio.lua` 里
--     `bulldoze = { "bulldoze/track.wav" }` —— 即原版推土机铲除轨道时用的那一个
--     （路面是 `bulldoze/street.wav`、模块是 `bulldoze/module.wav`，各自独立）。
--   它的绝对路径 = `::/gui/construction/sound/bulldoze/track.wav`
--     （`::/` = 基础数据根，模组里引用基础素材就写这个前缀 —— 依据
--      `base/content/buildings/townbuildingutil.lua:61` 的
--      `"::/buildings/shared/sound/selected_residential_0.wav"` 同款用法；
--      本 mod rev 74 的实测日志也已证实 `::/…` 形式能被
--      `api.gui.sound.playRandomSoundEffect` 接受并成功播放）。
--   ⚠️ 全局表 `ConstructionSFX`（construction_sfx.gres.lua）里**只有**建造/取消/坡度
--     四个音，没有铲除音 ⇒ 移除工具**必须走资源路径**，不能走全局表。
--  优先用**游戏全局音效表**（原版 manager_window.tl 的 guiCompSFX.CheckboxCheck 同款），
--  取不到就**直接给资源路径**（FilePath 数组）。两条都失败会在日志留一行，便于定位。
local SFX_FALLBACK = {
	ok   = {
		"::/gui/construction/sound/build/module.wav",
		"::/gui/construction/sound/tool/build.wav",
	},
	fail = {
		"::/gui/guidesystem/sound/guide_0.wav",
	},
	--- ★ rev 79：移除工具 = 游戏内"铲除轨道"的音效（见上）。
	remove = {
		"::/gui/construction/sound/bulldoze/track.wav",
	},
}

--- 按资源路径逐个试播（全局表之外的第二/第三条路）。
--   `tag` 只用于日志去重键（每个来源各留一条成功日志，互不掩盖）。
--   ⚠️ 错误累积表叫 `errs` —— 别用 `log`，那会遮蔽本文件的 `log()` 函数。
local function playByPath(paths, tag, errs)
	for _, pth in ipairs(paths) do
		local okP, errP = pcall(function() api.gui.sound.playRandomSoundEffect({ pth }) end)
		if okP then
			M.logOnce("sfx-ok-path-" .. tag, "音效：资源路径播放成功（" .. pth .. "）")
			return true
		end
		errs[#errs + 1] = pth .. ":" .. tostring(errP)
	end
	-- 再兜一层：若存在 api.gui.sound.play(路径)，也试一次
	if api.gui.sound.play ~= nil then
		for _, pth in ipairs(paths) do
			local okP, errP = pcall(function() api.gui.sound.play(pth) end)
			if okP then
				M.logOnce("sfx-ok-play-" .. tag, "音效：sound.play 播放成功（" .. pth .. "）")
				return true
			end
			errs[#errs + 1] = "play(" .. pth .. "):" .. tostring(errP)
		end
	end
	return false
end

--- @param success boolean 本次提案是否被引擎接受
--- @param tool    string|nil `"insert"` / `"replace"` / `"remove"`（来自 `planResult.mode`）
--   ★ rev 79：`tool` 决定用哪套音效 —— 只有**移除**工具换成"铲除轨道"音；
--     插入 / 替换**完全不变**（用户明确要求），失败音（guide_0）三者也都不变。
function M.playBuildSfx(success, tool)
	if api.gui == nil or api.gui.sound == nil then
		M.logOnce("sfx-nosound", "播放音效失败：api.gui.sound 不可用")
		return false
	end
	local isRemove = (tool == "remove")
	local tag = isRemove and "remove" or "build"
	local errs = {}
	local paths, useGlobalTable
	if isRemove then
		-- 移除工具：**无论成功/被拒都用铲除轨道的音效**（它就是"拆"这个动作的声音）。
		paths = SFX_FALLBACK.remove
		useGlobalTable = false   -- 全局表里没有铲除音（见上）
	elseif success then
		paths = SFX_FALLBACK.ok
		useGlobalTable = true    -- 成功时优先用全局表 ConstructionSFX.ConfirmBuild
	else
		paths = SFX_FALLBACK.fail
		useGlobalTable = false   -- 失败音由用户指定为 guide_0.wav，不走全局表
	end
	-- ① 游戏全局音效表（**仅"插入/替换成功"时**用 ConfirmBuild）：
	if useGlobalTable then
		local t = nil
		pcall(function() t = ConstructionSFX end)
		if t ~= nil then
			local cand = t.ConfirmBuild
			if cand ~= nil then
				local ok, err = pcall(function() api.gui.sound.playRandomSoundEffect(cand) end)
				if ok then
					M.logOnce("sfx-ok-" .. tag, "音效：全局表播放成功（ConfirmBuild）")
					return true
				end
				errs[#errs + 1] = "全局表报错:" .. tostring(err)
			else
				errs[#errs + 1] = "全局表缺字段"
			end
		else
			errs[#errs + 1] = "ConstructionSFX=nil"
		end
	end
	-- ② / ③ 走资源路径
	if playByPath(paths, tag, errs) then return true end
	M.logOnce("sfx-fail-" .. tag, "播放音效全部失败: " .. table.concat(errs, " / "))
	return false
end


--- 把任意对象（表 / userdata）的字段描述成一行字符串（诊断用）。
--  · 表 → 直接列键；· userdata → 先试 asTable()，再逐个试候选字段名。
--  目的：TF 的引擎对象多是 userdata（ProposalData / cmdData / collisionInfo…），
--  看不到字段就只能靠"试探 + 日志"。base/tealdef 里也没有这些运行时对象的字段。
local DUMP_FIELDS = {
	"errorState", "errors", "messages", "critical", "costs", "cost",
	"collisionInfo", "collisions", "isValid", "valid", "success",
	"proposal", "resultProposalData", "resultEntities", "entities",
	"addEntities", "removeEntities", "result", "data",
}
function M.describeObj(obj)
	if obj == nil then return "nil" end
	local t = type(obj)
	if t == "table" then return "table 键=[" .. keyList(obj) .. "]" end
	if t ~= "userdata" then return t .. " = " .. tostring(obj) end
	local asT = nil
	pcall(function() asT = obj:asTable() end)
	if type(asT) == "table" then return "userdata:asTable 键=[" .. keyList(asT) .. "]" end
	local found = {}
	for _, k in ipairs(DUMP_FIELDS) do
		local okv, v = pcall(function() return obj[k] end)
		if okv and v ~= nil then
			local desc = type(v)
			if desc == "table" then desc = "table[" .. keyList(v) .. "]"
			elseif desc == "userdata" then desc = "userdata"
			else desc = desc .. "=" .. tostring(v) end
			found[#found + 1] = k .. ":" .. desc
		end
	end
	return "userdata，可读字段: " .. (#found > 0 and table.concat(found, " | ") or "（候选名都不通）")
end

function M.dumpObj(obj, label)
	log(tostring(label) .. " ⇒ " .. M.describeObj(obj))
end

--- 取车站的完整 params（含 modules 与 tracks/length 等）
function M.getParams(entity)
	local con = safe(api.engine.getComponent, entity, api.type.ComponentType.CONSTRUCTION)
	if con == nil or con.params == nil then return nil end
	return con.params
end

--- ★★ 取「用于重建的完整参数表」——这是 v0.8.0 修崩溃的关键
--
-- 崩溃现象（用户实测）：
--   Exception type: Configuration error
--   Error message: key not found / key='variant'
--   In function: lua::Table::Get (framework/src/framework/lua/Value.cpp:25)
--   UI 层级: "action-modulebuilder", "tool-variant-modules", "tool-construction-menu-modules"
--   ⇒ 插入列之后，用原版模块建造器悬浮到蓝色节点上就崩。
--
-- 根因：`Engine.Component.Construction.params`（Lua 记录，tealdef 只声明 seed/year/modules）
--   **不含引擎内部维护的键**（例如 `variant`）。我用 `shallowCopy(con.params)` 当重建参数，
--   于是重建出来的车站把这些键丢了；引擎的模块建造器稍后读 `variant` 时，C++ 的
--   `lua::Table::Get` 是**抛异常**而不是返回 nil ⇒ 直接崩游戏。
--
-- 做法（安全的混合）：
--   ① 先放 Lua 记录的键（值都是普通类型，最保险）；
--   ② 再把 `params_native` 里**记录里没有的**键补进来（`variant` 这类内部键就在这里）；
--   ③ modules 由调用方覆盖成新表。
function M.getRebuildParams(con)
	local record = (con ~= nil) and con.params or nil

	local native = (con ~= nil) and con.params_native or nil
	local extra = nil
	if native ~= nil then
		-- 首选 asTable()；失败再手工遍历 next/find
		local ok, t = pcall(function() return native:asTable() end)
		if ok and type(t) == "table" then
			extra = t
		else
			local ok2, t2 = pcall(function()
				local o = {}
				local k = native:next()
				while k ~= nil do
					o[k] = native:find(k)
					k = native:next(k)
				end
				return o
			end)
			if ok2 and type(t2) == "table" then extra = t2 end
		end
	end

	-- ★ v0.22.0 重写：**以 native 为底、record 覆盖**。
	--   2026-10-08 实测日志出现过"native 8 键进、结果 7 键出（丢 specialization）"，
	--   与逐对复制的语义自相矛盾（疑似 params 代理表迭代不稳定）。
	--   改成 native 全量打底后，数学上保证结果 ⊇ native 的全部键；record 只做覆盖补充。
	local out = {}
	if type(extra) == "table" then
		for k, v in pairs(extra) do out[k] = v end
	end
	local added = 0
	if type(record) == "table" then
		for k, v in pairs(record) do
			if out[k] == nil then
				out[k] = v
				added = added + 1
			end
		end
	end
	-- 硬校验：native 有的键，out 一个都不能少（缺了就地补 + 大声记）
	if type(extra) == "table" then
		for k, v in pairs(extra) do
			if out[k] == nil then
				out[k] = v
				M.log("!! getRebuildParams: native 键 [" .. tostring(k) .. "] 丢失，已强制补入（请把日志发我）")
			end
		end
	end

	M.logOnce("rebuild-params-" .. tostring(added) .. "-" .. tostring(extra ~= nil),
		"getRebuildParams: 记录键=[" .. keyList(record) .. "]" ..
		" native键=[" .. keyList(extra) .. "]" ..
		" record补入=" .. tostring(added) ..
		" ⇒ 结果键=[" .. keyList(out) .. "]")
	return out
end

--- 从车站现有的模块条目里挑出**某一族基准**的素材名（同族取任意一个）。
--   ★ rev 86（单模块替换）：把轨道换成客运站台时，自动配上**这座车站自己那款**
--     雨棚 / 地道口 —— 否则换出来的站台光秃秃的，与旁边的不一致。
--   拿不到就返回 nil（内核那边 `put()` 会跳过 ⇒ 站台照旧能建出来，只是没附属）。
function M.stationAssetByBase(modules, base)
	if type(modules) ~= "table" then return nil end
	for id, entry in pairs(modules) do
		local d = layout.decode(id)
		if d ~= nil and d.base == base then
			local n = layout.entryName(entry)
			if type(n) == "string" and n ~= "" then return n end
		end
	end
	return nil
end

--- 从 params 推断车站形态（用于站房规则）
--
-- ★ 通用化：优先【从 modules 自身推断】，不再依赖原版 templateIndex 语义
--     · cargo：存在货运站台模块（base 6400000）→ 货运站
--     · head ：存在"端站站房"模块（站房族里 id >= 3700000 的两个子族）→ 尽头式
--   原版 templateIndex（ti%2==1 为端站、ti>=6 为货运）只作为最后兜底，
--   因为别的车站 mod 的 templateIndex 含义未必相同。
function M.stationInfo(params)
	local cells, info = layout.read(params and params.modules)

	local cargo = false
	for _, c in ipairs(cells) do
		if c.kind == "platform_cargo" then cargo = true; break end
	end
	local head = false
	for _, id in ipairs(info.buildings) do
		-- headLeft = 3400000 + 300000, headRight = 3400000 + 400000
		if id >= 3700000 then head = true; break end
	end

	if params ~= nil and params.templateIndex ~= nil then
		local ti = params.templateIndex
		if not cargo and ti >= 6 then cargo = true end
		if not head and (ti % 2 == 1) then head = true end
	end

	return { head = head, cargo = cargo, templateIndex = params and params.templateIndex }
end

-- ===== 素材枚举（下拉框数据源） ==============================================

-- 原版车站脚本给轨道槽位写的模块名规则（modular_station.script.lua 155-160 行）：
--     "<前缀>" .. streetTemplate 的资源名把 "::" 换成 "__"
--   例：::/infrastructure/track/standard/standard.street_template
--        → ::/trainstation___/infrastructure/track/standard/standard.street_template
--   （"::/trainstation_" + "__/infrastructure/…" ⇒ 三个下划线）
local DEFAULT_TRACK_PREFIX = "::/trainstation_"

-- 底层轨道模板所在的路径片段
local TRACK_HINT = "/infrastructure/track/"

-- ===== 资产显示名与年代（下拉框的"给人看"的那一层） ==========================
--
-- ★ 为什么要读资源自己的 description.name（2026-10-11 用户需求）：
--   下拉框以前显示的是**技术短名**（`standard` / `platform_cargo_era_a`），玩家看不懂。
--   原版每条 street_template / module 的定义里都带 `description.name`，它是**本地化键**
--   （如 `_("TRACK_STANDARD_NAME")`），引擎在加载资源时已按**当前游戏语言**解析好 ——
--   原版 GUI 就是这么用的（`gui/construction/construction_react_util.tl`：
--    `name = module.description.name`，连排序键都是 `a.description.name < b.description.name`）。
--   ⇒ 直接读它就能拿到中文/英文名，**不需要在 mod 里维护任何翻译表**；
--     第三方 mod 新增的资产同样自动有名字（拿不到时才回落技术短名）。
--
-- ★ 为什么还要读 availability（年代区间）：
--   原版站台是按**类型**命名的，同一个类型的 A/B/C 三个年代**共用一个名字**
--   （`platform_passenger_era_a/b/c` 都叫「客运平台」）⇒ 只显示本地化名会出现
--   三条一模一样的项。而它们的 availability 是三段干净的年代
--   （0–1950 / 1950–1990 / 1990–0），正好拿来消歧。
--
-- 全部 pcall + 校验，任何一步失败都返回 nil，由调用方回落 ——
--   ① 离线单测（fengari）里没有 api.res，顶层绝不能炸；
--   ② 个别资源没写 description；
--   ③ 翻译缺失时某些实现会把**键名**原样回传（全大写+下划线），这种也当无效。

--- 技术短名（本地化名拿不到时的兜底，以及极端重名时用于消歧）。
--   例：`::/infrastructure/track/standard/standard.street_template` → `standard`
local function assetShortName(path, suffix)
	local s = tostring(path or "")
	local tail = s:match("([^/]+)$") or s
	if suffix ~= nil then tail = tail:gsub(suffix, "") end
	return tail
end

--- 取资源的本地化显示名。拿不到 / 明显是未解析的键名 ⇒ nil。
local function resDisplayName(desc)
	if desc == nil then return nil end
	local d, n
	pcall(function() d = desc.description end)
	pcall(function() n = d and d.name end)
	if type(n) ~= "string" or n == "" then return nil end
	if n:match("^[A-Z0-9_]+_NAME$") or n:match("^[A-Z0-9_]+_DESCRIPTION$") then return nil end
	return n
end

--- 取资源的可用年份区间（0 = 开区间）。两端都是 0（= 一直可用）⇒ nil。
local function resAvailability(desc)
	if desc == nil then return nil end
	local a, f, t
	pcall(function() a = desc.availability end)
	pcall(function() f = a and a.yearFrom end)
	pcall(function() t = a and a.yearTo end)
	f, t = tonumber(f) or 0, tonumber(t) or 0
	if f == 0 and t == 0 then return nil end
	return f, t
end

-- ===== 年份可用性（2026-10-13 用户需求） =====================================
--
-- 需求：mod 详情页新增勾选项「仅可选择当前年份可用轨道/站台」。
--   · 勾选   ⇒ 按**当前年份**滤掉不可用资产，且下拉直接显示资产名（不补年代后缀）；
--   · 不勾选 ⇒ 显示全部年份，命名规则与旧版一致（重名补年代区间）。
--
-- ★ availability 的语义（取证：api/tealdef/api/type.d.tl:3938）
--     record Availability
--         yearFrom / yearTo : integer
--         notifyWhenAvailable : boolean   -- 只决定"何时弹提示"
--         notificationGroup : string      -- 提示分组
--         notificationSortKey : integer   -- 提示排序
--     end
--   ⇒ **只有 yearFrom / yearTo 参与"能不能用"的判定**，其余三个是通知用的装饰字段。
--     所以不存在"年份落在可用区间内、但 availability 为 false"这种情况 ——
--     "可用"就是且只是"年份落在区间里"，判定直接读这两个字段，没有例外分支。
--
-- ★ 区间开闭（与游戏完全一致；原版两处同款写法）
--     gui/construction/construction.tl:2628
--     gui/main/menu_category_util.tl  getAvailableObjectsSorted()
--       (yearFrom == 0 or yearFrom <= year) and (yearTo == 0 or year < yearTo)
--   ⚠️ yearTo 是**开区间**（`<`，不是 `<=`）；两端为 0 表示"不限"。
--      UI 上沿用原版写法显示「– 1950 / 1950 – 1990 / 1990 –」（见 M.rangeText）：
--      显示格式跟原版一致，判定口径以本函数为准。

--- 某资源在 `year` 年可用吗？**纯函数**（离线可测）。
--   from / to 传 nil 或非数字 ⇒ 当 0（不限）。
--   year 拿不到 ⇒ 返回 **true（不筛）** —— 宁可多给几项，
--   也绝不因为读不到年份就把玩家的资产全藏起来。
function M.isAvailableAtYear(from, to, year)
	local f = tonumber(from) or 0
	local t = tonumber(to) or 0
	local y = tonumber(year)
	if y == nil then return true end
	if f ~= 0 and y < f then return false end
	if t ~= 0 and y >= t then return false end
	return true
end

--- 纯函数：按年份滤掉不可用项，返回**新表**（不改入参）。
--   items = { { path = ..., from = ..., to = ... }, ... }（缺 from/to 视为不限）
--   ⚠️ 这里**不**做"筛空了怎么办"的兜底 —— 那是调用方的策略：
--      本工具必须保持可用，所以 `bg_state.ensureAssets` 里有一条
--      "筛完啥都不剩 ⇒ 回落未筛" 的保险。
function M.filterAvailable(items, year)
	local out = {}
	for _, it in ipairs(items or {}) do
		if M.isAvailableAtYear(it.from, it.to, year) then out[#out + 1] = it end
	end
	return out
end

--- 当前游戏年份；拿不到返回 nil（调用方按"不筛"处理）。
--   取证：api/tealdef/api/engine/util.d.tl:1033  `getYear : function() : integer`
--   原版自己也在世界脚本里用它：
--     game_mechanics/company/explorations/exploration_plane.script.tl
--     `local year = api.engine.util.getYear()`
function M.currentYear()
	local ok, y = pcall(function() return api.engine.util.getYear() end)
	if not ok then return nil end
	y = tonumber(y)
	if y == nil then return nil end
	return math.floor(y)          -- 引擎给整数年；防御性取整，免得小数年被判成"还没到"
end

-- ===== mod 详情页配置项：年份筛选开关 ========================================
--
-- 开关声明在 mod.json 的 `params`（uiType = CheckBox）；游戏会在 **mod 详情页左侧**
-- 「设置」区自动渲染成复选框 —— 渲染代码取证：
--   gui/menu/mod_manager_react_util.tl 「local modParamsInputs = {}」那一段
--   （区块标题就是 `_("Settings")`，内容来自 `mr:getModDesc(modId).params`）。
--
-- ★ 取值约定（取证：gui/main/script_param_util.tl 的 CheckBox 分支）
--     内置复选框 `value = param.currentValue - 1`，回调 `onValueChange(value + 1)`
--   ⇒ 引擎存的是 **1-based 下标**：1 = 否（未勾选），2 = 是（勾选）。
--   mod.json 的 params[].values 给两项（"否" / "是"），defaultIndex = 2（= 是）。
--   ★ rev 85（用户要求）：默认值从 1（否）改成 2（是）—— 即**默认按当前年份筛**。
--     ⚠️ 默认值只在"存档里还没有这条参数"时生效；已经存过"否"的存档需要玩家手动改。
--   ⚠️ 读值口径不变：1 = 否、2 = 是（引擎写的就是这个下标）。
--
-- ★ 读取通道：`api.engine.config.getModParams() : { string : table }`
--   取证：api/tealdef/api/engine.d.tl  `record Config … getModParams`
--   外层键 = modId，内层 = `params[].key` → 取值（运行期转储见下面 yearFilterEnabled
--   里那段 `mod params:` 摘录）。原版自用样例：game_mechanics/towns/towns.script.tl
--     `api.engine.config.getModParams()[""]["isMapEditor"]`
--   全程 pcall + 类型校验：读不到（没 API / 模组不在表里）就按"未勾选"处理，
--   绝不因为多了一个开关而让建造菜单出问题；但**参数只是还没写进存档**时按
--   mod.json 的默认值处理（见下），免得"界面显示是、脚本当否"。
local MOD_ID = "advanced_station_editor"
local YEAR_FILTER_KEY = "aseYearFilter"

--- 读「仅可选择当前年份可用轨道/站台」开关。
-- @return enabled : boolean   勾选了没有
-- @return raw     : any       引擎给的原值（日志用，便于实机核对）
-- @return source  : string    "index" | "bool" | "unset" | "no-api" | "no-mod"
function M.yearFilterEnabled()
	local ok, params = pcall(function() return api.engine.config.getModParams() end)
	if not ok or type(params) ~= "table" then
		if debugPrint then
			M.logOnce("yf-no-api",
				"[ASE] 年份筛选：读不到 mod 参数（api.engine.config.getModParams 不可用）⇒ 按未勾选处理")
		end
		return false, nil, "no-api"
	end
	local mine = params[MOD_ID]
	if type(mine) ~= "table" then
		-- ★ 兜底：外层键万一不是 modId（引擎换了命名口径、或 mod 被改名），
		--   就**扫一遍**所有子表，谁带我们这个 key 就用谁。
		--   这一环是唯一没法离线验证的（参数是引擎在运行时塞进来的），
		--   所以宁可多写 8 行，也不让玩家遇到"勾了没反应"。
		for k, sub in pairs(params) do
			if type(sub) == "table" and sub[YEAR_FILTER_KEY] ~= nil then
				if debugPrint then
					M.logOnce("yf-scan",
						"[ASE] 年份筛选：外层键不是 modId，已按 key 扫描命中（外层键 = " ..
						tostring(k) .. "）")
				end
				mine = sub
				break
			end
		end
	end
	if type(mine) ~= "table" then
		-- ★ rev 85：整张表里都没有我们的 mod ⇒ 说明这一把**没有任何值被写过**
		--   （运行期转储取证：`mod params: | urbangames_deluxe_upgrade_pack: { }` ——
		--     没被玩家改过的 mod 只会留一个空表，甚至整条都不出现）。
		--   ⇒ 按 mod.json 声明的默认值（defaultIndex = 2 = 是）处理，
		--     这样"界面显示『是』、脚本却按『否』跑"的错位不会发生。
		--   玩家一旦显式改过，值必然存在（1 = 否 / 2 = 是）⇒ 绝不覆盖玩家的选择。
		if debugPrint then
			M.logOnce("yf-no-mod",
				"[ASE] 年份筛选：getModParams() 里找不到本 mod 的参数 ⇒ "
				.. "按 mod.json 的默认值（是）处理")
		end
		return true, nil, "no-mod"
	end
	local v = mine[YEAR_FILTER_KEY]
	if type(v) == "boolean" then return v, v, "bool" end
	if type(v) == "number" then return v >= 2, v, "index" end   -- 1 = 否，2 = 是
	-- ★ rev 85：**参数还没被写进存档** ⇒ 按 mod.json 声明的默认值（`defaultIndex = 2` = 是）处理。
	--   why 不能简单返回 false：那样会出现"界面上勾选框显示『是』（引擎按 defaultIndex
	--   渲染）、脚本却按『否』跑"的错位 —— 玩家会看到默认值像没生效。
	--   取证（本机 crash_dump 里的运行期转储，`mod params:` 段）：
	--       | mod params:
	--       |   urbangames_deluxe_upgrade_pack: { }
	--       |   : { ["advancedOptions.reforestation"] = 2, ... isMapEditor = false, ... }
	--     ⇒ 外层键 = modId（基础游戏用 ""），内层 = `params[].key` → 取值。
	--   玩家**显式改过**时一定读得到（1 = 否）⇒ 这条兜底不会覆盖玩家的选择。
	if debugPrint then
		M.logOnce("yf-unset",
			"[ASE] 年份筛选：存档里还没有这个参数 ⇒ 按 mod.json 的默认值（是）处理")
	end
	return true, v, "unset"
end

--- 一次读全筛选所需的状态（开关 + 当前年份），供 `bg_state.ensureAssets` 直接用。
--   `active` 才是"真的要筛"：开关打开 **且** 拿得到当前年份。
function M.yearFilterState()
	local enabled, raw, source = M.yearFilterEnabled()
	local year = M.currentYear()
	return {
		enabled = enabled,
		raw = raw,
		source = source,
		year = year,
		active = (enabled == true) and (year ~= nil),
	}
end

--- 年份区间的短文本。沿用**原版自己的写法**：base.mo 里的键就是 `"{from} – {to}"`
--   （连字符是 U+2013 EN DASH + 两侧空格；已确认各语言 .mo 都在用这个字形，不会被
--    渲染成豆腐块 —— 对比当年全角"｜"踩过的坑）。
--   开区间只显示有界的那一侧：`– 1950`（到 1950） / `1990 –`（1990 起）。
function M.rangeText(f, t)
	f, t = tonumber(f) or 0, tonumber(t) or 0
	if f == 0 and t == 0 then return nil end
	if f == 0 then return "– " .. tostring(t) end
	if t == 0 then return tostring(f) .. " –" end
	return tostring(f) .. " – " .. tostring(t)
end

--- 技术短名（UI 侧兜底用；`.module` / `.street_template` 会被剥掉）。
M.shortAssetName = assetShortName

--- 纯函数：**就地**给重名的显示名补后缀，返回被改写的条数。
--
-- ★ 为什么是纯函数：它是下拉值的最后一层保护，一旦算错会直接显示给玩家。
--   放这里就能用离线单测（fengari）钉住，不必进游戏才能验证。
--
-- 三段式（保证"永不出现两条完全同名"）：
--   ① 数出撞名的 label；
--   ② 给撞名的项取后缀 —— `tagOf(i)` 优先（一般是年代区间），空则 `altOf(i)`（一般是技术短名）；
--      再数一遍"label+后缀"是否也撞；
--   ③ 写入：(label .. wrap(后缀))；万一"同名 + 同年代"仍撞，退回 `altOf(i)`。
--
-- @param labels {string}  显示名数组（**就地改写**）
-- @param tagOf  function(i : integer) : string|nil  首选后缀
-- @param altOf  function(i : integer) : string      兜底后缀
-- @param wrap   function(tag : string) : string     把后缀包成最终拼接串（语言相关，由 UI 传）
-- @return 被改写的条数
function M.disambiguate(labels, tagOf, altOf, wrap)
	local count = {}
	for _, label in ipairs(labels) do count[label] = (count[label] or 0) + 1 end

	local tag, count2 = {}, {}
	for i, label in ipairs(labels) do
		if (count[label] or 0) > 1 then
			local t = tagOf(i)
			if t == nil or t == "" then t = altOf(i) end
			tag[i] = t
			count2[label .. "\1" .. t] = (count2[label .. "\1" .. t] or 0) + 1
		end
	end

	local n = 0
	for i, label in ipairs(labels) do
		if tag[i] ~= nil then
			local t = tag[i]
			if (count2[label .. "\1" .. t] or 0) > 1 then t = altOf(i) end
			labels[i] = label .. wrap(t)
			n = n + 1
		end
	end
	return n
end

--- 下拉候选项的附加信息缓存。键 = 下拉里实际使用的那个 path 串。
--   listTracks / listPlatforms 每轮重建各自的表，assetInfo() 兼容两者。
local trackInfo = {}
local platformInfo = {}

--- 某个下拉候选项的附加信息 { name = <本地化名或 nil>, from = , to = }。
function M.assetInfo(path)
	local s = tostring(path or "")
	return trackInfo[s] or platformInfo[s]
end

--- 某个下拉候选项的本地化名（拿不到返回 nil，由调用方回落技术短名）。
function M.assetName(path)
	local info = M.assetInfo(path)
	return info and info.name or nil
end

--- 某个下拉候选项的可用年份区间（拿不到返回 nil, nil）。
function M.assetYears(path)
	local info = M.assetInfo(path)
	if info == nil then return nil, nil end
	return info.from, info.to
end

-- ===== 资源枚举缓存（★ 2026-10-12 卡顿修复） ================================
--
-- ★★ 为什么必须缓存 ★★
--   `M.plan()` **每帧**都会被调用（onHover 的悬浮预览），而 plan 里
--   `学习车站前缀 → trackSuffixes() → M.listTracks()` —— 那是对
--   `streetTemplateRep.getAll()` 的**全量**遍历（本机 1000+ 条街道模板）
--   外加每个候选一次 `rep.get()`。悬浮时每帧跑一趟 ⇒ 主线程被吃掉一大块。
--   现在只算一次，由 `bg_state.ensureAssets(force)` 在**菜单重建时**调用
--   `M.invalidateAssets()` 失效（那正是轨道集合可能变化的时机）。
--   ⚠️ 本文件里所有 `listXxx()` 的返回值都是**只读共享表**，调用方不得就地修改。

--   ★★ 缓存键 = `api.res.<rep>` **那个对象本身**（2026-10-12）★★
--     生产环境里 `api.res.streetTemplateRep` 是同一个 userdata，键恒等 ⇒ 一直命中，
--     没有任何额外开销；而一旦 rep 被换掉 —— 离线单测逐段换假 api、引擎热重载资源 ——
--     键自然失配 ⇒ 自动重算。
--     ⚠️ 刻意**不**把"记得调 invalidateAssets()"当成唯一失效途径：靠调用方守规矩的
--        缓存迟早会因为漏调一处而变成脏数据（本次单测 5 连挂就是这个形态）。
--     `M.invalidateAssets()` 保留给"rep 换了但内容也变了"的场景（菜单重建时由 bg_state 调）。
local tracksCache, tracksCacheRep = nil, nil
local platformsCache, platformsCacheRep = nil, nil
local suffixesCache, suffixesCacheOf = nil, nil

--- 强制让下次 listTracks / listPlatforms 重新枚举（轨道集合可能变化的时机调用）。
function M.invalidateAssets()
	tracksCache, tracksCacheRep = nil, nil
	platformsCache, platformsCacheRep = nil, nil
	suffixesCache, suffixesCacheOf = nil, nil
end

--- 这个资源"出现在建造菜单里"吗？（`menuCategory.categories` 非空）
--   ★ 判据来源见 M.listTracks 里的长注释：Real Track Cant 克隆出来的内部变体
--     一律把 menuCategory 清空/置空（mod.script.lua:413 / :516），
--     而原版与正常轨道 mod 的模板都写着 `category = "tracks"`。
--   全程 pcall：任何 mod 的资源形态异常都只算"不在菜单里"，绝不抛异常打断建造菜单。
local function inBuildMenu(obj)
	if obj == nil then return false end
	local ok, res = pcall(function()
		local mc = obj.menuCategory
		if mc == nil then return false end
		local cats = mc.categories
		if type(cats) ~= "table" then return false end
		if #cats > 0 then return true end
		return next(cats) ~= nil            -- 非数组形态也认
	end	)
	return ok and res == true
end

-- ===== 特殊筛除规则表（★ 与年份开关**无关**，两种模式下都生效） ==============
--
-- 用户需求 6：有些资源"能枚举到、但不是给玩家选的"，必须在**任何**设置下都排除。
--   现在唯一的实例是 Real Track Cant 克隆出来的内部变体
--   （`_dv` / `_dvp` / `_dvf` / `_dvs`，6 类型 × 4 = 24 条，细节见 listTracks 的长注释）。
--
-- ★★ 为什么做成"表"而不是写死在主循环里（用户明确要求"支持快速添加"）：
--   以后再加一类特殊过滤，**只需往这张表里追加一条**，主循环、日志、单测都不用改。
--   新规则的写法（复制下面那条改即可）：
--
--     {
--         id   = "规则标识（日志/测试用，唯一）",
--         why  = "一句话讲清为什么该滤（会打进日志，便于日后回溯）",
--         test = function(ctx) : boolean   -- 返回 true = 命中 ⇒ 该资源被排除
--     },
--
--   规则里能拿到的一切（ctx）：
--     ctx.path   资源路径（如 "::/infrastructure/track/standard/standard_dv.street_template"）
--     ctx.short  技术短名（如 "standard_dv"）
--     ctx.desc   资源对象本身（可继续读 description / availability / menuCategory …）
--     ctx.inMenu 该资源是否通过"进建造菜单"判据（= inBuildMenu(ctx.desc)）
--
-- ⚠️ 「进不进建造菜单」这条**故意不放进这张表** —— 它性质不同：
--      · 它是**结构性**判据（原版建造菜单自己就这么筛），而且带
--        "全落空 ⇒ 回落未过滤"的保险（否则某个车站 mod 没写 menuCategory
--        就会把下拉清空）；本表的规则是"点名排除"，永远生效、没有回落。
local SPECIAL_EXCLUDES = {
	{
		id = "rtc_internal_variant",
		why = "Real Track Cant 克隆的内部替身（_dv/_dvp/_dvf/_dvs）：引擎内部用，建造菜单里看不到",
		-- 判据 = **技术短名的最后一段**恰好是这四个 token 之一。
		--   刻意用"整段全等"而不是 `:find("_dv")`：后者会误伤 `xxx_dvore` 这类正常名字。
		test = function(ctx)
			local tag = tostring(ctx.short or ""):match("_([%w]+)$")
			if tag == nil then return false end
			tag = tag:lower()
			return tag == "dv" or tag == "dvp" or tag == "dvf" or tag == "dvs"
		end,
	},
}

--- 这个资源命中哪条特殊筛除规则？返回规则表（含 id / why）或 nil。
--   逐条 pcall：某条规则写错只会"这条不生效"，绝不打断建造菜单。
function M.exclusionFor(ctx)
	for _, rule in ipairs(SPECIAL_EXCLUDES) do
		local ok, hit = pcall(rule.test, ctx)
		if ok and hit == true then return rule end
	end
	return nil
end

--- 供单测 / 日志使用（只读；调用方不得就地修改）。
M.specialExcludes = SPECIAL_EXCLUDES

--- 把"命中计数"整理成一行日志文本（`id×N`，按 id 排序保证稳定）。
local function exclusionLogText(excluded)
	local parts = {}
	for id, cnt in pairs(excluded) do parts[#parts + 1] = id .. "×" .. tostring(cnt) end
	table.sort(parts)
	return table.concat(parts, "、")
end

--- 枚举"车站可用轨道"。
--
-- ★ 修正（v0.4.1 实测）：streetTemplateRep 里**没有** "trainstation…" 开头的资源，
--   它们是车站脚本按上面的规则**拼出来的名字**，不是已注册的资源。
--   所以不能"扫含 trainstation 的条目"，而要反过来：
--     扫底层轨道模板（/infrastructure/track/…），自己按规则拼出车站模块名。
--   这样原版 + 订阅 mod 的轨道都会被列出来。
function M.listTracks()
	local rep = api.res and api.res.streetTemplateRep
	if tracksCache and tracksCacheRep == rep then return tracksCache end
	local out, seen = {}, {}
	local withMenu = {}                 -- 通过"菜单收录"判据的那些（见下）
	local excluded = {}                 -- 命中特殊筛除规则的计数（id → 条数），仅日志用
	trackInfo = {}
	if rep then
		local all = safe(function() return rep.getAll() end)
		if all then
			for id, name in pairs(all) do
				local n = tostring(name or "")
				if n ~= "" then
					local candidate = nil
					if n:find("trainstation", 1, true) then
						candidate = n                              -- 已是车站包装名，原样用
					elseif n:find(TRACK_HINT, 1, true) then
						candidate = DEFAULT_TRACK_PREFIX .. (n:gsub("::", "__"))
					end
					if candidate ~= nil and not seen[candidate] then
						seen[candidate] = true
						-- ★ 只对**候选条目**取一次资源对象（all 里绝大多数是城市道路模板，
						--   不做无谓的 get；候选一般只有个位数）。
						local st = safe(function() return rep.get(id) end)
						-- ★ 特殊筛除（SPECIAL_EXCLUDES，独立于年份开关、两种模式下都生效）：
						--   命中即整条丢弃 —— 连 trackInfo 都不登记（免得别处按 path 反查又把它捞回来）。
						local ctx = {
							path = n,
							short = assetShortName(n, "%.street_template$"),
							desc = st,
							inMenu = inBuildMenu(st),
						}
						local rule = M.exclusionFor(ctx)
						if rule ~= nil then
							excluded[rule.id] = (excluded[rule.id] or 0) + 1
						else
							out[#out + 1] = candidate
							local f, t = resAvailability(st)
							trackInfo[candidate] = { name = resDisplayName(st), from = f, to = t }
							if ctx.inMenu then
								withMenu[#withMenu + 1] = candidate
							end
						end
					end
				end
			end
		end
	end
	-- ★★ 第二道：只留"玩家在建造菜单里真能建"的轨道类型 ★★
	--   （2026-10-12 玩家报"同名轨道一大堆"的真凶）
	--   证据（本机实证）：
	--     · 原版只有 6 条车站轨道模板（`base/content/infrastructure/track.zip` 里
	--       high_speed / high_speed_catenary / simple / simple_catenary / standard /
	--       standard_catenary，各一个 `.street_template.lua`）；而游戏里枚举到 **30** 条。
	--     · 多出来的 24 条 = 6 × 4，来自 **Real Track Cant**（mod.io 6418700，modId `devers_1`）：
	--       它在加载时（`content/mod.script.lua` 的 `mod.postRunFn`）给**每一个**轨道类型克隆出
	--       `X_dvp` / `X_dv` / `X_dvf` / `X_dvs` 四个内部变体（实现曲线超高/倾斜），
	--       并明确写着 `t.menuCategory = nil   -- absente des menus`（:413）
	--       ⇒ 它们**不会**出现在建造菜单里，纯粹是引擎内部用的替身。
	--       它还给车站克隆了对应的模块（`cloneStationModule`，同文件 :516
	--       `menuCategory = { categories = {} }   -- absent du menu des modules de gare`）。
	--     · 这 24 个替身与本体**共用同一个 `description.name`**（都叫「高速铁轨」）
	--       ⇒ 下拉里出现一堆靠技术短名 `（high_speed_dv）` 才能区分的重复项。
	--   判据 = `menuCategory.categories` 非空 —— 这正是**原版建造菜单自己的收录条件**
	--   （`construction_react_util.tl:2443 getTrackDefinitions` 只按 roadType 过滤，
	--     真正决定"进不进菜单"的是定义里的 `menuCategory`）。
	--   ⚠️ 保险：万一某个车站 mod 的轨道压根没写 menuCategory，这里会全被滤掉 ⇒
	--      列表为空时**回落到未过滤的那份**（宁可多给几项，也不能让下拉变空）。
	--
	--   注（2026-10-13）：这 24 条现在**在更前面**就被 SPECIAL_EXCLUDES 点名排掉了
	--   （用户需求 6：这类过滤要独立于年份开关、且便于追加），所以本段通常
	--   不会再有东西可滤；它保留下来是为了兜住"没被点名、但确实不在建造菜单里"
	--   的资源 —— 两道判据各管一段，互不替代。
	local use = withMenu
	if #use == 0 then use = out end
	if #use ~= #out and debugPrint then
		M.logOnce("tracks-filtered-" .. tostring(#out) .. "-" .. tostring(#use),
			string.format("listTracks: 仓库枚举到 %d 条轨道，其中 %d 条在建造菜单里（不在菜单的已滤掉 %d 条）",
				#out, #use, #out - #use))
	end
	out = use
	table.sort(out)
	if next(excluded) ~= nil and debugPrint then
		M.logOnce("tracks-excluded",
			"[ASE] 特殊筛除（listTracks）：" .. exclusionLogText(excluded)
			.. string.format(" ⇒ 剩 %d 条候选", #out))
	end
	if #out == 0 then
		-- 兜底：原版三条
		out = {
			"::/trainstation___/infrastructure/track/simple/simple.street_template",
			"::/trainstation___/infrastructure/track/standard/standard.street_template",
			"::/trainstation___/infrastructure/track/high_speed/high_speed.street_template",
		}
		log("listTracks: 仓库枚举为空，使用原版兜底列表")
	else
		M.logOnce("listTracks-" .. tostring(#out), "listTracks: 仓库枚举到", #out, "条轨道")
	end
	tracksCache, tracksCacheRep = out, rep
	return out
end

--- 取下拉里显示的短名。
--   ★ 优先用资源自己的**本地化显示名**（跟随游戏语言，如「标准铁轨」/「Standard Tracks」），
--     拿不到才回落技术短名（把模块名前缀剥掉）。
function M.trackLabel(path)
	local s = tostring(path or "")
	local disp = M.assetName(s)
	if disp ~= nil then return disp end
	return assetShortName(s, "%.street_template$")
end

--- 从车站已有的轨道模块里"学"出它的模块名前缀。
--   规则（原版 modular_station.script.lua 第 360 行）：
--       trackModuleName = "<前缀>" .. (streetTemplate 的 "::" → "__")
--   原版与「更大的车站」等的默认前缀是 "::/trainstation_"，
--   第三方车站 mod 若改用别的前缀，这里能自动学出来。
--   做法：拿任何一个现有轨道模块名，去 streetTemplate 仓库里找后缀匹配，
--         前缀 = 模块名 减去 被匹配到的后缀。
--- build 出"底层模板后缀"清单：把 listTracks() 结果里的默认前缀剥掉，
--   再按 "::" → "__" 得到真正要匹配的后缀。
local function trackSuffixes()
	local tracks = M.listTracks()
	if suffixesCache and suffixesCacheOf == tracks then return suffixesCache end
	local out = {}
	for _, st in ipairs(tracks) do
		local underlying = st
		if underlying:sub(1, #DEFAULT_TRACK_PREFIX) == DEFAULT_TRACK_PREFIX then
			underlying = underlying:sub(#DEFAULT_TRACK_PREFIX + 1)
		end
		out[#out + 1] = (underlying:gsub("::", "__"))
	end
	suffixesCache, suffixesCacheOf = out, tracks
	return out
end

function M.learnTrackPrefix(params)
	local cells = layout.read(params and params.modules)
	local modules = {}
	for _, c in ipairs(cells) do
		if c.kind == "track" then
			local n = (type(c.entry) == "table" and c.entry.name) or c.entry
			if type(n) == "string" and n ~= "" then modules[#modules + 1] = n end
		end
	end
	if #modules == 0 then return DEFAULT_TRACK_PREFIX end

	local suffixes = trackSuffixes()
	for _, n in ipairs(modules) do
		for _, m in ipairs(suffixes) do
			if #n > #m and n:sub(-#m) == m then
				return n:sub(1, #n - #m)
			end
		end
	end
	return DEFAULT_TRACK_PREFIX
end

--- 把"下拉里选中的轨道名"改写成目标车站真正认的那个名字。
--   下拉里的名字统一按原版前缀拼（可读、稳定），
--   但写入车站前要换成该车站实际使用的前缀，否则引擎不认。
function M.retargetTrack(params, asset)
	if type(asset) ~= "string" or asset == "" then return asset end
	local prefix = M.learnTrackPrefix(params)
	if prefix == nil or prefix == DEFAULT_TRACK_PREFIX then return asset end
	if asset:sub(1, #DEFAULT_TRACK_PREFIX) == DEFAULT_TRACK_PREFIX then
		return prefix .. asset:sub(#DEFAULT_TRACK_PREFIX + 1)
	end
	return asset
end

--- 枚举"车站可用站台"。按 ModuleDesc.type 过滤：
--   取 passenger_platform / cargo_platform / platform 之类，
--   排除 roof / addon / stairs 等附属（需求明确要求附属模块不出现在下拉里）。
local PLATFORM_TYPES = {
	passenger_platform = true,
	cargo_platform = true,
	platform = true,
}
local EXCLUDE_TYPE_HINT = { "roof", "addon", "stair", "underpass", "decoration" }

function M.listPlatforms()
	local rep = api.res and api.res.moduleRep
	if platformsCache and platformsCacheRep == rep then return platformsCache end
	local out, seen = {}, {}
	local excluded = {}                 -- 命中特殊筛除规则的计数（id → 条数），仅日志用
	platformInfo = {}
	if rep then
		local all = safe(function() return rep.getAll() end)
		if all then
			for id, name in pairs(all) do
				local desc = safe(function() return rep.get(id) end)
				if desc and desc.type then
					local t = tostring(desc.type)
					local keep = PLATFORM_TYPES[t] == true
					if not keep then
						-- 宽松匹配：名字里含 platform 且不含附属关键词
						local low = t:lower()
						if low:find("platform", 1, true) then
							local bad = false
							for _, hint in ipairs(EXCLUDE_TYPE_HINT) do
								if low:find(hint, 1, true) then bad = true; break end
							end
							keep = not bad
						end
					end
					if keep then
						local n = tostring(name or "")
						if n ~= "" and not seen[n] then
							seen[n] = true
							-- ★ 特殊筛除（SPECIAL_EXCLUDES）：与年份开关无关，两种模式下都生效。
							--   同一张规则表、同一个判据 —— 轨道侧怎么滤，站台侧就怎么滤
							--   （Real Track Cant 也给车站克隆了模块，规则天然覆盖到）。
							local rule = M.exclusionFor({
								path = n,
								short = assetShortName(n, "%.module$"),
								desc = desc,
								inMenu = inBuildMenu(desc),
							})
							if rule == nil then
								-- ★ label 现在是**本地化显示名**（跟随游戏语言），
								--   只有在资源没写 description 时才回落技术短名。
								--   重名（原版 A/B/C 三个年代同名）由 UI 侧补年代区间消歧。
								local yrFrom, yrTo = resAvailability(desc)
								platformInfo[n] = { name = resDisplayName(desc), from = yrFrom, to = yrTo }
								out[#out + 1] = {
									path = n,
									label = platformInfo[n].name or assetShortName(n, "%.module$"),
									kind = t,
									span = (t == "cargo_platform") and 2 or 1,
								}
							else
								excluded[rule.id] = (excluded[rule.id] or 0) + 1
							end
						end
					end
				end
			end
		end
	end
	table.sort(out, function(a, b) return a.path < b.path end)
	if next(excluded) ~= nil and debugPrint then
		M.logOnce("platforms-excluded",
			"[ASE] 特殊筛除（listPlatforms）：" .. exclusionLogText(excluded)
			.. string.format(" ⇒ 剩 %d 条候选", #out))
	end
	platformsCache, platformsCacheRep = out, rep
	return out
end

-- ===== 雨棚 / 地道口候选（rev 96，用户需求） ==================================
--
-- ★ 判定口径（2026-11-06 调研，见 docs/宽度上限与车站范围-冲突根因与雨棚可行性.md §2.8）：
--   槽位 type 与模块 type 是同一个字符串协议（引擎规则：only modules of the same type
--   can be built on this slot，`api/type.d.tl:1451`）。
--     · 客运站台 → 槽位 passenger_platform_roof / passenger_platform_addon
--     · 货运站台 → 槽位 cargo_platform_roof    / cargo_platform_addon
--   原版只提供客运那两族的模块；货运两族**一个模块都没有** ⇒ 候选为空 ⇒ UI 自动隐藏。
--   ⇒ 所以"货运站台不能加雨棚"不需要写死，按 type 枚举自然就空了。

M.ROOF_TYPE = {
	platform_pax   = "passenger_platform_roof",
	platform_cargo = "cargo_platform_roof",
}
M.ADDON_TYPE = {
	platform_pax   = "passenger_platform_addon",
	platform_cargo = "cargo_platform_addon",
}

--- 资源名比较用的归一化（去掉任意 `<modId>::` 前缀）。
local function resTail(s)
	s = tostring(s or "")
	return (s:gsub("^.-::", ""))
end

--- 当前年份 → 原版年代字母（与 `modular_station.script.lua:102-104` 的 getEra 一致）。
function M.eraOf(year)
	local y = tonumber(year)
	if y == nil then return nil end
	if y >= 1990 then return "c" end
	if y >= 1950 then return "b" end
	return "a"
end

--- 原版地道口模块名（按年代）。
--   取证：`modular_station.script.lua:174`
--   `addon_platform_passenger_stairs_era_<era>.module`。
--
--   ★★ 必须**回到资源仓库取真实名字**，不能自己拼裸路径（2026-11-07 自查发现）：
--     过去这里直接返回 `"/stations/rail/modular_station/addon_…module"`（单斜杠裸名）。
--     裸名在**原版**车站里成立，但写进 `params.modules` 后再由**本 mod 的车站脚本**解析时，
--     会被当成"本 mod 命名空间下的路径"（`advanced_station_editor::/stations/…` 不存在）
--     ⇒ 地道口条目指向一个不存在的模块（不报错，只是不出现）。
--     这正是生成器要给 `params.modules` 里的模块名补 `::/` 的原因（见 `qualifyBaseResources`）。
--     ⇒ 优先取 `moduleRep.getAll()` 里的原名（一定可用）；仓库读不到才退回原裸路径
--     （= 旧行为，保证不引入新风险）。
local underpassNameCache = {}
function M.underpassAssetForYear(year)
	local era = M.eraOf(year)
	if era == nil then return nil end
	local cached = underpassNameCache[era]
	if cached ~= nil then return cached end

	local tail = "/stations/rail/modular_station/addon_platform_passenger_stairs_era_" .. era .. ".module"
	local name = nil
	local rep = api and api.res and api.res.moduleRep
	if rep ~= nil then
		local all = safe(function() return rep.getAll() end)
		if all ~= nil then
			for _, v in pairs(all) do
				local n = tostring(v or "")
				if n ~= "" and resTail(n) == tail then
					name = n
					break
				end
			end
		end
	end
	if name == nil then
		-- 仓库读不到（离线 / 资源仓库还没就绪）⇒ 原样返回裸路径，**不缓存**
		--   （缓存了就等于把"暂时读不到"固化成永久值）。
		return tail
	end
	underpassNameCache[era] = name
	return name
end

local roofsCache, roofsCacheKey = nil, nil

--- 枚举某类站台可用的雨棚模块（已按当前年代过滤）。
-- @param stationKind "platform_pax" | "platform_cargo"
-- @param year 当前年份；nil = 不按年代筛（拿不到年份时宁可多给）
-- @return { {path=, label=} }，按 path 排序；货运恒为空表（没有该 type 的模块）
function M.listRoofs(stationKind, year)
	local want = M.ROOF_TYPE[stationKind]
	if want == nil then return {} end
	local rep = api.res and api.res.moduleRep
	if rep == nil then return {} end
	local key = want .. "|" .. tostring(year)
	if roofsCache ~= nil and roofsCacheKey == key and roofsCache.rep == rep then
		return roofsCache.list
	end

	local out, seen = {}, {}
	local all = safe(function() return rep.getAll() end)
	if all then
		for id, name in pairs(all) do
			local desc = safe(function() return rep.get(id) end)
			if desc ~= nil then
				local t = safe(function() return tostring(desc.type) end)
				if t == want then
					local n = tostring(name or "")
					if n ~= "" and not seen[n] then
						local f, availTo = resAvailability(desc)
						if M.isAvailableAtYear(f or 0, availTo or 0, year) then
							seen[n] = true
							out[#out + 1] = {
								path = n,
								-- 显示名**原样**取游戏内名称（用户 11-07 定：不自行加工，
								-- 原版中文「平台顶棚。」的句号是官方翻译自带的，照实显示）。
								label = resDisplayName(desc) or assetShortName(n, "%.module$"),
								from = f, to = availTo,
							}
						end
					end
				end
			end
		end
	end
	table.sort(out, function(a, b) return a.path < b.path end)

	-- 同名消歧：原版 a/b/c 三款都叫「平台顶棚」——同一批候选里重名的补年代区间，
	--   否则玩家在下拉里分不出选的是哪一款（与 listPlatforms 的做法一致）。
	local count = {}
	for _, it in ipairs(out) do count[it.label] = (count[it.label] or 0) + 1 end
	for _, it in ipairs(out) do
		if (count[it.label] or 0) > 1 then
			local f = tonumber(it.from) or 0
			local to = tonumber(it.to) or 0
			local span
			if f == 0 and to == 0 then span = nil
			elseif to == 0 then span = string.format("%d+", f)
			elseif f == 0 then span = string.format("-%d", to)
			else span = string.format("%d-%d", f, to) end
			if span ~= nil then it.label = it.label .. " (" .. span .. ")" end
		end
	end

	roofsCache = { rep = rep, list = out }
	roofsCacheKey = key

	-- 诊断（模型换页/年份变化时只打一次）：玩家报"下拉里没有我要的那款"时，
	-- 第一眼就能看到到底是没枚举到、还是被年代过滤掉了。
	local head = {}
	for i = 1, math.min(3, #out) do head[i] = tostring(out[i].label) end
	M.logOnce("roofs-" .. want .. "-" .. tostring(year),
		string.format("[ASE] 雨棚候选(%s @%s 年) %d 条: %s",
			want, tostring(year), #out, table.concat(head, " | ")))
	return out
end

--- 默认选哪一款雨棚。
--   ① 车站**已经在用**的那款（视觉一致，对第三方车站也成立）；
--   ② 否则原版「平台顶棚」当前年代那一款（用户需求 4）；
--   ③ 都没有 ⇒ nil（= 无雨棚）。
function M.defaultRoofPath(list, modules, year, stationKind)
	if type(list) ~= "table" or #list == 0 then return nil end
	local function has(path)
		if path == nil then return nil end
		local wantTail = resTail(path)
		for _, it in ipairs(list) do
			if resTail(it.path) == wantTail then return it.path end
		end
		return nil
	end

	local existing = M.stationAssetByBase(modules, layout.ROOF_BASE)
	local hit = has(existing)
	if hit ~= nil then return hit end

	if stationKind == "platform_pax" then
		local era = M.eraOf(year)
		if era ~= nil then
			hit = has("/stations/rail/modular_station/platform_passenger_roof_era_" .. era .. ".module")
			if hit ~= nil then return hit end
		end
	end
	return nil
end

--- 默认下拉下标（**1 = 无雨棚**，n+1 = list[n]）。
--   用户需求 4：`passenger_platform_roof` 默认选游戏原版的「平台顶棚」（当前年代那款）；
--   其余（货运、或年代拿不到）默认「无雨棚」。
--   注意下标口径与 UI 一致：候选列表本身不含"无雨棚"那一项。
function M.defaultRoofIndex(list, year, stationKind)
	if type(list) ~= "table" or #list == 0 then return 1 end
	local picked = 1
	if stationKind == "platform_pax" then
		local era = M.eraOf(year)
		if era ~= nil then
			local want = resTail("/stations/rail/modular_station/platform_passenger_roof_era_" .. era .. ".module")
			for i, it in ipairs(list) do
				if resTail(it.path) == want then picked = i + 1; break end
			end
			if picked == 1 then
				-- 没命中就留证据：era / 期望路径 / 实际首项，一次就能看出是年代不对还是资源名不同
				M.logOnce("roof-default-miss-" .. era .. "-" .. tostring(#list),
					string.format("[ASE] 雨棚默认未命中：era=%s 期望 %s，候选首项 %s",
						era, want, tostring(list[1] and list[1].path)))
			end
		end
	end
	M.logOnce("roof-default-" .. tostring(stationKind) .. "-" .. tostring(year) .. "-" .. tostring(#list),
		string.format("[ASE] 雨棚默认下标 %d（%s，%s 年，候选 %d 条）",
			picked, tostring(stationKind), tostring(year), #list))
	return picked
end

-- ===== 规划（不产生副作用） ==================================================

-- ===== 用「离光标最近的槽位」定位列 ==========================================

--- 安全读 Vec3f 的 x/y/z（userdata，字段名或下标两种都试）
local function v3(v)
	if v == nil then return nil end
	local x, y, z
	local ok = pcall(function() x, y, z = v.x, v.y, v.z end)
	if not ok or x == nil then
		ok = pcall(function() x, y, z = v[1], v[2], v[3] end)
		if not ok then return nil end
	end
	return x, y, z
end
M.v3 = v3

--- 光标世界坐标 (wx, wy) → 车站的第几列 i。
--
-- 走过的弯路（v0.5.0 → v0.6.1，两次都静默失败）：
--   ① 自己写「纯 Lua 行主序表求逆」：`conComp.transf` 是 **Mat4f userdata**，
--      `type(m) ~= "table"` 直接返回 nil ⇒ 永远定位失败。
--   ② 改用 `api.type.Mat4f.transformPosition`：**`api.type.Mat4f` 根本不存在**
--      （那个记录不暴露在 `api.type` 下）⇒ `m4 == nil` 直接 return ⇒ 同样失败。
--
-- 现在的做法（无任何引擎 helper 依赖，可离线单测）：
--   · 引擎 Mat4f 支持 `m[i]` 下标；约定取证自原版 scripts/mat4.tl：
--       getTransl -> vec3.new(m[13], m[14], m[15])；print 第一行 m[1],m[5],m[9],m[13]
--     ⇒ 列主序 + 列向量：R 的第 c 列 = m[(c-1)*4+1 .. (c-1)*4+3]，平移 = m[13..15]
--   · `slot.transf` 是「相对建造原点」的局部变换（原版 addSlot 写的是
--     mat4.rotZYXTransl(0, vec3.new(i*5+offset, j*40, 0))），
--     于是  世界坐标 = mat4LocalToWorld(construction.transf, getTransl(slot.transf))
--   · 每个槽位的 slot.id 又能被布局内核解码成 i —— 直接拿到"第几列"，
--     比"反变换世界坐标再除以格宽"更稳。
--
-- @return i, j, slotId, dist2   或 nil
function M.pickColumn(conComp, wx, wy)
	if conComp == nil or conComp.slots == nil or #conComp.slots == 0 then return nil end
	local T = conComp.transf
	if T == nil then return nil end
	if mathutil == nil then return nil end

	local W = layout.PLATFORM_WIDTH or 5

	-- ★★ 定列（2026-10-08 定案，取证自原版 addSlot）：
	--   `slot.local_x = i * platformWidth + offset`，而 offset 恰好是该模块的
	--   **几何中心修正**：1 格模块 offset = 0（中心 = i*W）；货运站台 2 格
	--   offset = W/2（中心 = i*W + W/2 = (i+0.5)*W）。
	--   ⇒ **槽位坐标 = 该模块所占格子的几何中心** ⇒ 格子 i 跨 [i*W - W/2, i*W + W/2)
	--   ⇒ 光标所在的列 = round(localX / W)。
	--   ⚠️ 曾两次搞错：v0.38 以为"槽位在格子左边缘"而用 nearest（多算半格）、
	--      v0.40 又用 floor(localX/W)（少算半格）。两次都表现为"图标差半格/一列"。
	local localX = mathutil.projectLocalX(T, wx, wy)
	local colI = nil
	if localX ~= nil then colI = math.floor(localX / W + 0.5) end

	local bestSlot, bestI, bestJ, bestD = nil, nil, nil, math.huge
	local minI, maxI = nil, nil
	local scanned, firstDiag = 0, nil
	for _, slot in ipairs(conComp.slots) do
		-- 先用布局内核解码：只考虑"能换算成格子"的槽位（站房族/未知族跳过）
		local d = layout.decode(slot.id)
		if d ~= nil and d.kind ~= "building" and d.kind ~= "unknown" then
			scanned = scanned + 1
			local lx, ly, lz = mathutil.mat4Translation(slot.transf)
			local sx, sy
			if lx ~= nil then
				sx, sy = mathutil.mat4LocalToWorld(T, lx, ly, lz)
			end
			if firstDiag == nil then
				firstDiag = string.format("首个可解码槽位 id=%s local=(%s,%s) world=(%s,%s)",
					tostring(slot.id), tostring(lx and math.floor(lx * 100) / 100),
					tostring(ly and math.floor(ly * 100) / 100),
					tostring(sx and math.floor(sx * 100) / 100),
					tostring(sy and math.floor(sy * 100) / 100))
			end
			if minI == nil or d.i < minI then minI = d.i end
			if maxI == nil or d.i > maxI then maxI = d.i end
			if sx ~= nil then
				local dx, dy = sx - wx, sy - wy
				local dist2 = dx * dx + dy * dy
				if dist2 < bestD then
					bestD, bestSlot, bestI, bestJ = dist2, slot, d.i, d.j
				end
			end
		end
	end
	if bestSlot == nil then
		-- 失败时打一条诊断，便于一次定位（光标 vs 车站原点 vs 首个槽位）
		local ttx, tty = mathutil.mat4Translation(T)
		M.logOnce("pick-diag-" .. tostring(scanned), string.format("pickColumn 诊断: 车站原点=(%s,%s) 光标=(%.1f,%.1f) 可解码槽位=%d/%d  %s",
			tostring(ttx and math.floor(ttx * 100) / 100),
			tostring(tty and math.floor(tty * 100) / 100),
			wx, wy, scanned, #conComp.slots, tostring(firstDiag)))
		return nil
	end

	-- 采用"按中心取整"的列号；允许指向车站两端之外各一列（空列也能当插入基准）。
	-- 越界太多时退回"最近槽位"。
	local resI = bestI
	if colI ~= nil and minI ~= nil and colI >= minI - 1 and colI <= maxI + 1 then
		resI = colI
	end
	-- ★ rev 69：文案里**不能再放 localX** —— 它每帧都在变，会让 `logOnce` 的
	--   "文案比较"永远判新 ⇒ 变相变成每帧一条（rev 68 日志里 88 条/秒的丢弃就是这么来的）。
	--   可变维度（列号）放**键**里，文案里只放该列号下稳定的量。
	M.logOnce("pick-" .. tostring(resI),
		string.format("pickColumn: 列 i=%s（最近槽位 i=%s，槽位范围 [%s,%s]）",
			tostring(colI), tostring(bestI), tostring(minI), tostring(maxI)))
	return resI, bestJ, bestSlot.id, bestD
end

--- ★★ rev 86（用户需求）：单模块替换 —— 找出**光标最近的那个模块条目** ★★
--
-- 【为什么不能用 pickColumn】
--   槽位是"该格**或相邻格**有模块"才生成的（`modular_station.script.lua:557/617`）
--   ⇒ 一列上会有**空槽位**；而且站房族的槽位 id 根本解不出 i。
--   "最近槽位"与"光标下真实存在的模块"经常不是同一个 —— 整列替换时无所谓
--   （列号一样），但单模块替换必须精确到**格子**。
--
-- 【判据】直接在 `params.modules` 的**键**里找最近：每个键都能解码出 (i, j)，
--   模块中心局部坐标与原版 `addSlot` 的 offset 完全一致：
--     1 格模块（轨道 / 客运站台）⇒ (i * W, j * L)
--     2 格模块（货运站台）       ⇒ ((i + 0.5) * W, j * L)   ← 跨两格，中心在两格之间
--   再经 `conComp.transf` 变换到世界坐标，取 XY 平面距离最小者。
--
-- ⚠️ **不加距离阈值**：`filter` 已经保证实体是可编辑的模块化车站，
--   光标也一定在它附近；加阈值反而会在"站在轨道缝隙上"时误判成"没有模块"。
--
-- @return i, j, slotId, kind, dist2  或 nil
function M.pickModule(conComp, wx, wy)
	if conComp == nil or mathutil == nil then return nil end
	local T = conComp.transf
	if T == nil then return nil end
	local modules = conComp.params and conComp.params.modules
	if type(modules) ~= "table" then return nil end

	local W = layout.PLATFORM_WIDTH or 5
	local L = layout.PLATFORM_LENGTH or 40
	local best = nil
	for id, entry in pairs(modules) do
		local d = layout.decode(id)
		if d ~= nil and d.i ~= nil and layout.NEW_BASE[d.kind] ~= nil then
			local sp = layout.SPAN[d.kind] or 1
			local sx, sy = mathutil.mat4LocalToWorld(T, (d.i + (sp - 1) / 2) * W, d.j * L, 0)
			if sx ~= nil then
				local dx, dy = sx - wx, sy - wy
				local dist2 = dx * dx + dy * dy
				if best == nil or dist2 < best.dist2 then
					best = { i = d.i, j = d.j, id = id, kind = d.kind, dist2 = dist2 }
				end
			end
		end
	end
	if best == nil then
		M.logOnce("pickmod-none", "pickModule: 车站里没有一个可替换的模块（track / 客运 / 货运站台）")
		return nil
	end
	M.logOnce("pickmod-" .. tostring(best.i) .. "-" .. tostring(best.j),
		string.format("pickModule: 目标模块 i=%s j=%s 类型=%s（从 params.modules 的键里取最近）",
			tostring(best.i), tostring(best.j), tostring(best.kind)))
	return best.i, best.j, best.id, best.kind, best.dist2
end

--- ★ 悬浮高亮：在"某一列"上生成**持续跳动**的定位图标（用户需求）。
--
--  依据（原版取证）：`gui/hud/marketing_display.script.tl`、`greenification_display.script.tl`
--    `api.gui.spawnEphemeralHudImage(icon, entityOrNil, ?, Vec3f.position, lifetimeSec, ?)`
--      · icon 用资源路径，**不带 @2x**（引擎自动挑 @2x）
--      · 第 2/3 参可以都给 nil —— 只用世界坐标
--
--  ⚠️ 这类图标**没有"静止常驻"模式**：它出生后自己上浮 + 淡出（原版 IconLifetime = 3 秒）。
--     ⇒ 只能"想清楚要哪一种观感"，二选一（都实测过）：
--       A. **同一时刻只 1 枚**（间隔 >= 存活）：干净、不叠影（**当前采用**：间隔 1.2 / 存活 1.2）。
--       B. **高频生成糊成一团**（间隔 << 存活）：看着像常驻亮点，但会糊、偏暗（v0.35 试过，已否）。
--     上下运动：v0.43.0 起改成"生成高度随周期下降"（见 MARK_FALL_TOP）——
--       叠加"引擎固有上浮"之后净运动向下，用来呼应"插入"这个动作。
--
--  位置（用户指定，v0.38.0 定稿）：**以列为单位**，与该列上鼠标停在哪一行无关 ——
--    · 纵向：**车站整体的纵向中点**（info.jMin/jMax）。
--      ⚠️ 这里踩过一次：v0.36 用「该列**自己**模块的中点」，但各列长度可以不同
--        （实测该列轨道只有 4 格、车站整体 5~6 格）⇒ 图标比车站中点高了约一格（40 m），
--        用户反馈「偏上」。而且**新列本来就会铺满车站整体的 j 范围**
--        （layout.buildColumn(..., jFrom=info.jMin, jTo=info.jMax)）
--        ⇒ 用车站中点才与「插入落点」的语义一致。
--    · 横向：**分模式**（v0.45.0）—— 插入 = 该列（含跨格）的右边缘（"向右插入"的落点）；
--      替换 = 该列（含跨格）的几何中心（跨格列 ⇒ 落在两格之间的那条线上）。详见 M.markLocalPos。
--
--- ★ 列高亮图钉的**局部坐标**（纯函数 ⇒ 可离线单测；这块位置已反复错过三次）。
--   · 横向（★★ v0.45.0：**插入 / 替换 的落点不同**，用户 2026-10-08 指出）：
--       mode = "replace" ⇒ 该列（含跨格）的**几何中心** = (startI + (span-1)/2) * W
--         替换是"原地换掉选中列"，所以箭头要指着这一列自己；
--         跨格列（货运站台占 2 格 = 第 i 格 + 第 i+1 格）⇒ 中心落在**两格之间的那条线**上
--         （i + 0.5 处），正是用户要的"箭头在这两格中间（横向看）"。
--       mode = "insert"（缺省）⇒ 该列（含跨格）的**右边缘** = (startI + span) * W - W/2
--         固定"向右插入"⇒ 图钉要标出新列将被插进去的那条临界线。
--     格子以槽位为中心：第 i 格中心 = i*W、右边缘 = i*W + W/2。
--   · 纵向：整站 j 范围的中点 = (jMin + jMax) / 2 * L
--     （格子 j 跨 [j*L - L/2, j*L + L/2)；两种模式一致 —— 用户确认"纵向是对的，不用改"）。
--   @param mode "insert" | "replace" | "remove" | "module"（nil / 其它值一律按 insert 处理，向后兼容）
--   @param atJ  仅 `mode == "module"` 用：目标模块所在的那一行
--   @return lx（米，局部 x）, ly（米，局部 y）
--
--   ★ rev 86 新增 `mode == "module"`（单模块替换，用户需求「位于悬浮模块正中间」）：
--     横向与"列几何中心"同款（1 格 ⇒ si*W；2 格货运站台 ⇒ (si+0.5)*W，落在两格之间）；
--     **纵向改成该模块自己那一行**（atJ * L）—— 其余三种模式纵向都是整站中点，
--     只有单模块替换需要指着**某一格**（用户明确要求"位于悬浮模块正中间"）。
function M.markLocalPos(startI, span, jMin, jMax, mode, atJ)
	local W = (mathutil ~= nil and mathutil.PLATFORM_WIDTH) or 5
	local L = (mathutil ~= nil and mathutil.PLATFORM_LENGTH) or 40
	local sp = span or 1
	local si = startI or 0
	local lx
	if mode == "module" then
		lx = (si + (sp - 1) / 2) * W
		return lx, (tonumber(atJ) or 0) * L
	end
	if mode == "replace" or mode == "remove" then
		-- 整列（含跨格）的几何中心：span=1 ⇒ si*W；span=2 ⇒ (si+0.5)*W
		-- ★ rev 75：移除工具与替换同款（用户要求"箭头图标位置和逻辑和替换工具一致"）
		lx = (si + (sp - 1) / 2) * W
	else
		lx = (si + sp) * W - W / 2
	end
	local ly = 0
	if jMin ~= nil and jMax ~= nil then ly = (jMin + jMax) / 2 * L end
	return lx, ly
end

--- ★ rev 86：车站复制 / 宽度上限修改 的图钉落点 —— 用户需求「在第 0 列~第 i 列
--- （最右侧列）的中间，也就是横向在 0~i 列的中间，垂直居中」。
--   横向：列 0..iInclusive 的中点 = iInclusive / 2 * W（iInclusive 为最右占用列）；
--   纵向：整站 j 范围的中点（与插入/替换一致）。
--   纯函数 ⇒ 可离线单测。
function M.markWholeStationPos(iInclusive, jMin, jMax)
	local W = (mathutil ~= nil and mathutil.PLATFORM_WIDTH) or 5
	local L = (mathutil ~= nil and mathutil.PLATFORM_LENGTH) or 40
	local hi = tonumber(iInclusive) or 0
	local lx = hi / 2 * W
	local ly = 0
	if jMin ~= nil and jMax ~= nil then ly = (jMin + jMax) / 2 * L end
	return lx, ly
end

-- ===== 自带贴图的路径解析（★★ v0.43.0 修正：上一版的写法根本不显示） =====
--
-- 【故障实证】2026-10-08 游戏日志（userdata/local/crash_dump/stdout.txt）：
--     Texture error: Could not find texture '::/bg_editor/icons/arrow_down_gold.tga'
--   写 `/bg_editor/icons/xxx.tga` 时，贴图 FilePath 的解析根是 **base 命名空间（`::/`）**，
--   不是"本 mod 的 content"。
--   ⚠️ 更坑的是：**贴图找不到时 spawnEphemeralHudImage 不报错**（pcall 成功、返回 nil），
--   所以旧版那条"按序回退"链永远卡在第 ① 条上，玩家看到的就是一个占位小方块
--   —— 表现为"图标显示不出来"。
--   ⚠️ 别被 require 误导：`require "/bg_editor/bg_ops.lua"` 是能成功的（require 的搜索路径
--   含各 mod 命名空间），但**贴图 FilePath 的解析规则和 require 不是一回事**。
--
-- 【正解】官方口径（api/tealdef/main.d.tl:44-57）：
--     global resolve          : function(relativePath : string) : string   -- 相对**当前文件**
--     global getCurrentModId  : function() : string
--     global getOwningModId   : function() : string
--   社区模组的等价写法（mdhtr_footbridges）：`local modroot = "mdhtr_footbridges::/"` 再拼 `ui/xxx.tga`
--   ⇒ 自带贴图必须写成 **`<modId>::/<content 下的相对路径>`**。
--   本文件在 content/bg_editor/ 下 ⇒ resolve("icons/arrow_down_gold.tga")
--     = "advanced_station_editor::/bg_editor/icons/arrow_down_gold.tga"
local GOLD_ARROW_EXPLICIT = "advanced_station_editor::/bg_editor/icons/arrow_down_gold.tga"

--- 挑出"本 mod 自带贴图"的最终路径（纯函数 ⇒ 可离线单测）。
--   采用 `resolve()` 的结果**只有同时满足三个条件**才算数：
--     ① 是字符串且非空；
--     ② 含 "::/" 但**不以** "::/" 开头 —— 那是 base 命名空间，正是这次踩坑的形态；
--     ③ 路径里含 `marker`（默认 "/bg_editor/icons/"）—— 防"resolve 按**调用方文件**解析"
--        这个隐患：本文件是被 require 进来的，若它按 `bg_editor_tool.script.lua`（在
--        gui/construction/tools/ 下）解析，会得到一条**存在性错误但形态合法**的路径，
--        单看 ① ② 是拦不住的。
--   任何一条不满足 ⇒ 落到 `explicit`（显式命名空间写法，社区模组 mdhtr_footbridges 同款）。
function M.pickModIconPath(resolved, explicit, marker)
	local mk = marker or "/bg_editor/icons/"
	if type(resolved) == "string" and resolved ~= ""
		and resolved:find("::/", 1, true) ~= nil
		and resolved:sub(1, 3) ~= "::/"
		and resolved:find(mk, 1, true) ~= nil then
		return resolved
	end
	return explicit
end

--- 取"本文件所在目录"的贴图路径。resolve 在离线单测里不存在 ⇒ 必须 pcall 兜住。
local function resolveOwnIcon(relativePath)
	local ok, p = pcall(resolve, relativePath)
	if not ok then return nil end
	return p
end

-- 图标：自带的**金色向下箭头**（tools/gen_marker_icon.py 生成，48/96 两档）。
--   ★ 为什么要自带：原版能当标记用的图标多是 8-bit **灰度** TGA（无 alpha、四角不透明黑），
--     直接拿来当 HUD 图标会带一块黑方块（symbol_locate 就是这样）；原版好看的图标是
--     32-bit **RGBA**（如 gui/main/icons/symbol_emote_*_colored.tga，四角 alpha=0）。
--   ★ 回退**只留一条**（原版图钉）。引擎对"找不到的贴图"不报错 ⇒ 多条自带路径的
--     "按序尝试"没有意义（第一条永远'成功'），只会掩盖问题。
--     生效路径会 logOnce 出来。
--   resolve() 的原始结果另存一份，只用于日志核对（见 mark-ret 行）。
M.markIconProbe = resolveOwnIcon("icons/arrow_down_gold.tga")
M.markIcons = {
	M.pickModIconPath(M.markIconProbe, GOLD_ARROW_EXPLICIT),
	"::/gui/builtin/window/icons/symbol_locate.tga",
}
local MARK_ICONS = M.markIcons
-- ★ 这两个是**同一个杠杆**（没有删除接口，旧图标只能等 lifetime 自然淡出，见下）：
--   间隔 >= 存活 ⇒ 同一时刻只 1 枚（干净不叠影）；
--   鼠标换列时旧图标最多再活 MARK_LIFETIME 秒 —— 想让它更快消失就把 lifetime 调小。
--   2026-10-08 用户反馈"旧图标要立刻消失"，取 1.2 s。
local MARK_INTERVAL = 1.20        -- 生成间隔（秒）：>= 存活 ⇒ 同一时刻只 1 枚
local MARK_LIFETIME = 1.20        -- 单枚图标的存活时间（秒）

-- ★★ 下落动画（用户 2026-10-08 要求："图标的上浮动画能不能改成下降？会更契合插入这个动作"）
--
--   背景：引擎自带的出生动画是**固定的"上浮 + 淡出"**，没有开关（技能库已记录：这类图标
--   是一次性的，出生→上浮→淡出，无法关闭固有动画）。
--   正解：用"生成高度随周期线性下降"盖过它 ——
--     每过一个周期，生成高度从 MARK_FALL_TOP 平滑降到 MARK_FALL_BOT；
--     周期 == MARK_INTERVAL == MARK_LIFETIME ⇒ 复位恰好发生在"旧图标刚淡出、新图标刚淡入"
--     的那一瞬间，所以看不出跳变。
--   净效果 = 我们的下降速度（(13-4)/1.2 ≈ 7.5 m/s）减去引擎自身上浮（≈0.5 m/s）
--     ⇒ 仍然明确**向下**；自带箭头图标本身也是朝下的，方向一致。
local MARK_FALL_TOP = 13.0        -- 周期起点的生成高度（米）
local MARK_FALL_BOT = 4.0         -- 周期终点的高度（米）：落到轨道上方，读作"插入到位"
--- ★ rev 86（用户需求）：车站复制 / 宽度上限修改 的图钉**悬浮高度更高**。
--   为什么单独一个常数：这两个工具作用于**整座车站**（不是某一列），不下落、
--   也不该读作"插入到位"，所以给它一个比插入/替换的 13 m 起点更高的固定高度。
local MARK_WHOLE_Z = 18.0
local lastMarkAt, lastMarkKey = 0, nil

--- 下落动画的"生成高度"（纯函数 ⇒ 可离线单测）。
--   @param now 时钟（秒）   @param period 周期（秒）
--   @return 高度（米）：phase=0 ⇒ MARK_FALL_TOP；phase→1 ⇒ 趋近 MARK_FALL_BOT
function M.markFallHeight(now, period)
	local T = (type(period) == "number" and period > 0) and period or 1
	local t = tonumber(now) or 0
	local phase = t % T
	if phase < 0 then phase = phase + T end
	return MARK_FALL_TOP + (MARK_FALL_BOT - MARK_FALL_TOP) * (phase / T)
end

--- @param entity construction 实体（工具里 locateColumn 用的那个 con）
--- @param i 列号
--- @param j 鼠标所在行（仅用于诊断/回退，不影响位置 —— 位置只由列决定）
--- @param mode "insert" | "replace"（★ v0.45.0：决定横向落点，见 M.markLocalPos）
function M.markColumn(entity, i, j, mode)
	if entity == nil or i == nil then return false end
	if api.gui == nil or api.gui.spawnEphemeralHudImage == nil then
		M.logOnce("mark-noapi", "列高亮不可用：api.gui.spawnEphemeralHudImage 不存在")
		return false
	end

	-- 取时钟（自取，避免依赖别处的 local 声明顺序 —— 该坑已踩两次）
	local now = 0
	pcall(function() now = os.clock() or 0 end)

	-- 列/模式一变就立刻重建（位置只跟列与模式走，所以行变化不用管）
	-- ★ rev 86：`mode == "module"` 是例外 —— 它的落点**跟行走**（指着悬浮的那一格），
	--   所以键里必须带上 j，否则在同一列上下移动时图钉不会跟着挪。
	local key = tostring(mode or "insert") .. ":" .. tostring(i)
	if mode == "module" then key = key .. ":" .. tostring(j) end
	local moved = (key ~= lastMarkKey)
	if (not moved) and (now - lastMarkAt) < MARK_INTERVAL then return false end
	lastMarkAt = now
	lastMarkKey = key

	local conComp = safe(api.engine.getComponent, entity, api.type.ComponentType.CONSTRUCTION)
	if conComp == nil or conComp.transf == nil or mathutil == nil then return false end

	-- 读车站参数：拿纵向范围（info.jMin/jMax）与模块表（用于吸附整条列的起点）
	local modules = conComp.params and conComp.params.modules
	local _, info = layout.read(modules)
	-- 先吸附到"整条列"的起点与跨格数（货运站台占 2 格 ⇒ span=2，
	-- 替换时它的中心落在两格之间，插入时右边缘落在第 2 格右侧 —— 都不是第 1 格的位置）
	local startI, span = layout.resolveColumn(modules, i)
	startI = startI or i
	span = span or 1

	-- 位置（纯函数，见 M.markLocalPos / M.markWholeStationPos 的说明）：
	--   插入 ⇒ 该列（含跨格）右边缘；替换/移除 ⇒ 该列（含跨格）几何中心；
	--   单模块替换 ⇒ 悬浮模块自己那一格的几何中心；
	--   车站复制 / 宽度上限修改 ⇒ 0..最右列的中点、垂直居中（★ 悬浮高度更高，见下）
	local lx, ly, lz, posDesc
	if mode == "station" then
		lx, ly = M.markWholeStationPos(info.iMax, info.jMin, info.jMax)
		lz = MARK_WHOLE_Z
		posDesc = "0..最右列中点（整站）"
	else
		lx, ly = M.markLocalPos(startI, span, info.jMin, info.jMax, mode, j)
		-- 上下：**下落**（v0.43.0 起；原来是恒定高度 + 引擎自带上浮 ⇒ 看起来在往上飘）
		lz = M.markFallHeight(now, MARK_INTERVAL)
		posDesc = (mode == "module" and "模块几何中心")
			or ((mode == "replace" or mode == "remove") and "列几何中心")
			or "列右边缘"
	end

	local wx, wy, wz = mathutil.mat4LocalToWorld(conComp.transf, lx, ly, lz)
	if wx == nil then return false end

	-- 按序尝试图标路径，第一条不报错的就用它（并把生效的路径记进日志）。
	local ret, ok, err, used = nil, false, nil, nil
	for idx, iconPath in ipairs(MARK_ICONS) do
		local r
		ok = pcall(function()
			r = api.gui.spawnEphemeralHudImage(iconPath, nil, nil,
				api.type.Vec3f.new(wx, wy, wz), MARK_LIFETIME, true)
		end)
		if ok then
			ret, used = r, iconPath
			break
		end
		err = r
		M.logOnce("mark-path-" .. tostring(idx),
			string.format("列高亮图标路径 #%d 不可用（%s）: %s",
				idx, tostring(iconPath), tostring(r)))
	end
	-- 探测一次返回值类型：全游戏的字符串表里只有 spawnEphemeralHudImage /
	-- spawnEphemeralHudImageOnPath 两个函数（**没有删除接口**），
	-- 万一它返回可操作句柄，这里能立刻发现。
	-- ★ rev 69：**去掉"高度 z"** —— 它随下落动画每帧变化，加在文案里会让 `logOnce`
	--   永远判新 ⇒ 实测这就是刷屏源头之一（日志里这条重复出现了十几次）。
	M.logOnce("mark-ret", "列高亮图标: 生效路径 = " .. tostring(used) ..
		"；spawnEphemeralHudImage 返回类型 = " .. type(ret) ..
		"；resolve 探测 = " .. tostring(M.markIconProbe))
	if not ok then
		M.logOnce("mark-fail", "列高亮图标生成失败: " .. tostring(err))
		return false
	end
	-- 诊断：**按 模式+列** 去重 —— 这样日志里能看到每一列各自算出的位置，
	-- 便于核对"图标是不是落在该列应有的位置"。
	-- ★ rev 69：**去掉世界坐标（含随动画变化的 wz）**，只留局部落点与列信息
	--   —— 世界坐标由 `局部坐标 × 车站变换` 唯一决定，局部坐标对就够定位问题了。
	M.logOnce("mark-" .. tostring(mode) .. "-" .. tostring(i),
		string.format("列高亮: mode=%s 列 i=%d（起始 %d 跨 %d 格 ⇒ 横向 %s）局部=(%.1f, %.1f, %.1f)；车站 j=[%s,%s]",
			tostring(mode), i, startI, span, posDesc,
			lx, ly, lz, tostring(info.jMin), tostring(info.jMax)))
	return true
end

--- ★ rev 86：把图钉直接钉在**指定的世界坐标**上（车站复制工具"放置"阶段的落点预览）。
--
-- 为什么需要它（而不是复用 markColumn）：
--   `markColumn` 的落点是"某座建筑的局部坐标 × 该建筑变换"算出来的 —— 而"放置"的落点
--   是**光标本身**，不受任何既有建筑约束（用户需求 2：「再次点击则放置该车站」）。
--   两者共用同一套图标、同一个限流器（`lastMarkAt/lastMarkKey`），只是坐标来源不同。
--
-- @param wx, wy, wz 世界坐标（wz 可为 nil ⇒ 按 0 处理）
-- @param tag 仅供日志/限流键区分用途
function M.markWorldPos(wx, wy, wz, tag)
	if wx == nil or wy == nil then return false end
	if api.gui == nil or api.gui.spawnEphemeralHudImage == nil then
		M.logOnce("mark-world-noapi", "光标图钉不可用：api.gui.spawnEphemeralHudImage 不存在")
		return false
	end

	local now = 0
	pcall(function() now = os.clock() or 0 end)

	-- 限流键带上**量化后的坐标**（1 米）：光标移动超过 1 米才算"换了个地方"，
	-- 于是原地不动时不会反复重建，而移动时图钉会跟着走（间隔 = MARK_INTERVAL）。
	local key = string.format("world:%s:%d:%d", tostring(tag or ""),
		math.floor(wx + 0.5), math.floor(wy + 0.5))
	local moved = (key ~= lastMarkKey)
	if (not moved) and (now - lastMarkAt) < MARK_INTERVAL then return false end
	lastMarkAt, lastMarkKey = now, key

	local z = (tonumber(wz) or 0) + MARK_WHOLE_Z
	local pos = safe(function() return api.type.Vec3f.new(wx, wy, z) end)
	if pos == nil then return false end

	local ok, used = false, nil
	for _, iconPath in ipairs(MARK_ICONS) do
		local okSpawn, r = pcall(function()
			return api.gui.spawnEphemeralHudImage(iconPath, nil, nil, pos, MARK_LIFETIME, true)
		end)
		if okSpawn then
			ok, used = true, iconPath
			break
		end
		M.logOnce("mark-world-path", "光标图钉路径不可用: " .. tostring(iconPath))
	end
	if not ok then
		M.logOnce("mark-world-fail", "光标图钉生成失败（全部路径都不可用）")
		return false
	end
	-- ⚠️ 日志里**不能带实时坐标**：光标每帧都在动 ⇒ logOnce 的"文案比较"永远判新
	--   ⇒ 变相每帧一条（rev 68/69 踩过的坑，这条专门用 notag 去重）。
	M.logOnce("mark-world-ret", "光标图钉已启用: " .. tostring(used))
	return true
end

--- 读车站现状，给出"这一列是什么"的摘要，供 onHover 提示用。
function M.inspectColumn(params, atI)
	local cells, info = layout.read(params and params.modules)
	local kinds = layout.columnProfile(cells, atI, atI)
	local parts = {}
	for k, n in pairs(kinds) do parts[#parts + 1] = k .. "x" .. n end
	table.sort(parts)
	return {
		i = atI, jMin = info.jMin, jMax = info.jMax,
		iMin = info.iMin, iMax = info.iMax,
		summary = table.concat(parts, ", "),
		buildings = #info.buildings, unknown = #info.unknown, total = info.total,
	}
end

--- 规划一次插入/替换。返回 { ok, reason, newParams, report, proposal }
--   mode = "insert" | "replace"
--   opt  = { kind, asset, side, atI, head, roof, addon, maxI, minI, dryRun }
--   ★ `opt.dryRun = true`（悬浮预览）：只算布局与提示文案，**不建引擎提案**、
--     不取重建参数 —— 因为悬浮是**每帧**调用的（详见函数中段的取证注释）。
function M.plan(entity, mode, opt)
	local con = safe(api.engine.getComponent, entity, api.type.ComponentType.CONSTRUCTION)
	local params = (con ~= nil) and con.params or nil
	if params == nil or type(params.modules) ~= "table" then
		return { ok = false, reason = "no_params" }
	end
	local si = M.stationInfo(params)

	-- 轨道模块名要按"这个车站自己的前缀"改写（通用化支持第三方车站 mod）
	local asset = opt.asset
	if opt.kind == "track" then
		asset = M.retargetTrack(params, asset)
	end

	local spec = {
		kind = opt.kind,
		asset = asset,
		side = opt.side or "right",
		head = si.head,
		roof = opt.roof,
		addon = opt.addon,
		-- ★ 长度建造模式（2026-10-13 用户需求，rev 71）：
		--   1（缺省/nil/非法值）= 车站最大长度（旧行为）；
		--   2 = 跟随选中的轨道或站台（新列 j 范围与选中列一致，内核侧解释见
		--       bg_layout.planInsert / planReplace 的 followSelected）。
		--   窗口状态 → 这里的翻译点：bg_state.resolve() 透传 opt.lengthMode。
		followSelected = (tonumber(opt.lengthMode) == 2),
	}

	-- ★ rev 86（单模块替换）：换成**客运站台**时，自动沿用车站自己那款雨棚 / 地道口。
	--   理由：旧模块（轨道或货运站台）没有附属，新站台若不带雨棚会与旁边的站台不一致；
	--   而"车站用什么雨棚"这件事只有车站自己知道（年代不同型号不同）⇒ 从现有条目里借。
	-- ★★ rev 96（用户需求 2026-11-06）：雨棚与地道口正式进配置 ★★
	--   · `opt.roofSet == true` = 玩家在窗口里明确选过（含选「无雨棚」⇒ opt.roof = nil）
	--     ⇒ 以玩家为准，**不再**用"沿用已有"兜底（否则选了无雨棚会被又加回来）。
	--   · `opt.roofSet` 缺失（旧调用方 / 单测）⇒ 保持 rev 86 的沿用行为。
	--   · 整列（插入 / 替换）：雨棚**去头尾**（用户需求 5）；
	--     地道口按原版模板 / 长站规则自动铺（用户需求 6，规则在
	--     `layout.underpassPositions`），且**只对客运站台**生效。
	--   · 单模块替换：只换这一格，地道口沿用同格原有的（用户需求 6-③ 明确不新放）。
	if opt.kind == "platform_pax" then
		if opt.roofSet then
			spec.roof = opt.roof
		else
			spec.roof = opt.roof or M.stationAssetByBase(params.modules, layout.ROOF_BASE)
		end
		if mode == "module" then
			-- 用户需求 6-③：单模块替换**不新放**地道口。
			--   只沿用**这一格**原有的（换成另一种客运站台时不该把玩家的地道口弄丢）；
			--   不再从全站任意一格借 —— rev 86 的 `stationAssetByBase` 会给本来没有
			--   地道口的格子硬加一个，与"单模块只换这一格"的语义相悖。
			local hereAddon = nil
			if opt.atI ~= nil and opt.atJ ~= nil then
				hereAddon = layout.entryName(
					params.modules[layout.ADDON_BASE + 1000 * opt.atI + 10 * opt.atJ])
			end
			spec.addon = opt.addon or hereAddon
		else
			spec.roofSkipEnds = true
			spec.addonAuto = true
			spec.addon = opt.addon or M.underpassAssetForYear(M.currentYear())
		end
	end

	-- ★ 宽度上限：用车站自己的槽位范围（对任意车站 mod 都成立）。
	--   槽位范围只能"确证已到上限"，推不出确切上限 ⇒ 内核走两级判据，
	--   软越界时由 verifyAfterApply() 事后校验（真丢列就回滚 + 记下确切上限）。
	--   hardLimits 是**已经学到**的确切上限（key = construction 文件名）。
	local slotIMin, slotIMax = M.stationLimits(con)
	local curMin, curMax = layout.occupiedRange(params.modules)
	local hard = learnedLimits[tostring(con.fileName or "")]
	spec.slotIMin, spec.slotIMax = slotIMin, slotIMax
	spec.curMin, spec.curMax = curMin, curMax
	if hard ~= nil then
		spec.hardIMin, spec.hardIMax = hard.iMin, hard.iMax
	end

	-- ★ 站房实际占用列（决定"插入时要不要拆站房"）——见 M.buildingColumns 的说明。
	--   注意要传 params.modules：只有"参数里真的放了站房"的列才算数。
	local bcols = M.buildingColumns(con, params.modules)
	spec.buildingCols = bcols
	M.logOnce("bcols-" .. tostring(con.fileName) .. "-" .. table.concat(bcols, ","),
		string.format("站房占用列（已放置的站房条目）: [%s]（%d 列；用于判断插入时是否必须拆除站房）",
			table.concat(bcols, ","), #bcols))

	M.logOnce("limits-" .. tostring(slotIMin) .. "-" .. tostring(slotIMax) ..
		"-" .. tostring(curMin) .. "-" .. tostring(curMax),
		string.format("[ASE] 车站范围: 槽位 i∈[%s,%s] 当前占用 i∈[%s,%s] 已学上限=%s",
			tostring(slotIMin), tostring(slotIMax), tostring(curMin), tostring(curMax),
			hard and tostring(hard.iMax) or "未知"))

	local atI = opt.atI
	local newModules, report
	if mode == "insert" then
		newModules, report = layout.planInsert(params.modules, atI, spec)
	elseif mode == "remove" then
		-- ★ rev 75：移除工具 —— 删除选中的整列（含被空档隔开的模块、含货运站台
		--   的跨格），右侧剩余列整体向左补齐。列宽由内核 resolveColumn 自动吸附
		--   （轨道/客运站台 ⇒ 1 格，货运站台 ⇒ 2 格），不传 spanOld。
		--   remove 不新增任何模块 ⇒ spec 的 kind/asset/长度模式等字段都不参与。
		newModules, report = layout.planRemoveColumn(params.modules, atI)
	elseif mode == "module" then
		-- ★ rev 86（用户需求）：单模块替换 —— 只换 (atI, atJ) 这一格。
		--   格数变化时的平移规则全部在 `layout.planReplaceModule` 里（含货运站台特例）。
		newModules, report = layout.planReplaceModule(params.modules, atI, opt.atJ, spec)
	else
		newModules, report = layout.planReplace(params.modules, atI, spec)
	end
	-- ★ v0.46.0：把模块类型带进 report ⇒ describe() 能写出"新增轨道 / 替换为货运站台"。
	--   内核 report 本来不带 kind（它只关心几何），在适配层补一个字段最省事、也不动内核。
	-- ★ v0.47.0：**整体平移量** `report.shift`（带符号）—— 旧的 `shiftedCount` 是"被移动的
	--   模块条目总数"（每一行 j 各算一次 ⇒ 6、13 这种数），对玩家没有意义；改成
	--   "整个车站会被推出去多远"（插轨道 1 格 / 插货运站台 2 格 / 填空列 0 格 / 替换 = 宽度差）。
	--   内核的 shiftedCount **原样保留**（test_layout 大量断言它 + 日志诊断用）。
	if type(report) == "table" then
		report.kind = opt.kind
		report.shift = M.wholeShift(mode, report, opt.kind)
	end

	-- ★★ rev 89 定案（用户 2026-10-15 拍板方案 B）：孤立轨道段**一律拦在内核**，
	--   不再有"放行"分支 ⇒ 这里无需放行日志。被拦时 report.ok=false ⇒ 下一行原样
	--   透传 reason="lone_track" ⇒ 悬浮/点击都会显示用户指定文案
	--   （`ase_r_lone_track` = "该行为可能导致游戏闪退，请手动替换"）。
	if not report.ok then
		return { ok = false, reason = report.reason, report = report }
	end

	-- 宽度预检（可选）。
	-- ★ 通用化：默认不预检（maxI / minI 为 nil 时跳过），交给引擎自己判定，
	--   因为不同车站的横向上限不同（原版 16、更大的车站 40+、第三方各不相同）。
	--   玩家若在参数面板里显式选了上限，这里才做一次提前拦截。
	local _, infoNew = layout.read(newModules)
	local maxI = opt.maxI
	local minI = opt.minI
	if maxI ~= nil and infoNew.iMax ~= nil and infoNew.iMax > maxI then
		return { ok = false, reason = "over_width_max", report = report,
			detail = { iMax = infoNew.iMax, maxI = maxI } }
	end
	if minI ~= nil and infoNew.iMin ~= nil and infoNew.iMin < minI then
		return { ok = false, reason = "over_width_min", report = report,
			detail = { iMin = infoNew.iMin, minI = minI } }
	end

	-- ★ 诊断：把「引擎真实条目形态」和「我们产出的条目形态」各记一次。
	--   引擎契约（存档实测）：params.modules[id] = { name = "...", variant = <number> }，
	--   而 C++ 读 variant 缺键会**直接抛异常崩游戏**，所以这两行日志是排障关键。
	--   ★ 放在 dryRun 短路**之后**：这两个调用要遍历全部模块 + 拼串 + 排序，
	--     悬浮时每帧跑一遍纯属浪费（诊断只对"真的要发提案"的那一次有意义）。

	-- ★ 安全网 1：重叠体检。
	--   多格列（货运站台）的第二格里不该有任何模块 —— 一旦重叠，引擎会直接
	--   `Assertion false && "Duplicate edges found"` Fatal error 闪退（实测）。
	local overlaps = layout.findOverlap(newModules)
	if #overlaps > 0 then
		M.log("!! 布局重叠，已中止（否则引擎会 Duplicate edges 闪退）：" .. table.concat(overlaps, " / "))
		return { ok = false, reason = "overlap", report = report, problems = overlaps }
	end

	-- ★ 安全网 2：条目契约校验没通过就**不要**发提案（宁可报错也不崩游戏）。
	local badCount, badId = 0, nil
	for id, e in pairs(newModules) do
		if type(e) ~= "table" or e.name == nil or e.variant == nil then
			badCount = badCount + 1
			if badId == nil then badId = id end
		end
	end
	if badCount > 0 then
		M.log("!! 契约校验失败：有 " .. badCount .. " 个条目缺 name/variant（例 id=" ..
			tostring(badId) .. "），已中止以免崩游戏")
		return { ok = false, reason = "entry_contract", report = report }
	end

	-- ★★ dryRun（悬浮预览）：到此为止，**绝不创建引擎提案** ★★
	--
	--   根因取证（2026-10-12，玩家报「这版本改完之后严重的游戏卡顿」）：
	--     `onHover` 是**每帧**调用的，而它调用本函数时带着 `opt.dryRun = true`
	--     （注释写着"悬浮每帧都跑，只做布局规划"）。但 dryRun **从来没被读过** ——
	--     于是每帧都会往下走去
	--       ① `getRebuildParams(con)` ×2（各自 `params_native:asTable()` 一次），
	--       ② `api.engine.util.proposal.createProposalReplaceConstruction(...)`
	--          —— 那是**真正的重建提案**：引擎要重建整个车站的槽位/边、算造价与合法性。
	--     实测日志：一次悬浮测试里本函数被调用 **417 次**（`getRebuildParams`、
	--     `条目形态`、`pickColumn` 各 417 行），等于每秒几十次全量重建提案 ⇒ 主线程堵死。
	--     （rev 62 之前不明显，是因为那时选项常取不到、plan 早早返回失败；
	--       rev 62 起选择值稳定可解析 ⇒ 每帧都能走到提案那一步。）
	--
	--   ⇒ 悬浮只需要 `ok / reason / report`（提示颜色与文案）+ `conEntity`（引擎拒绝标记）。
	--     这三个上面都已算好 ⇒ 直接返回。`apply` 只接受**非 dryRun** 的 planResult，
	--     所以不可能出现"拿着没有 proposal 的结果去执行"。
	if opt.dryRun then
		return {
			ok = true, dryRun = true, report = report,
			stationInfo = si,
			-- `onHover` 里 `ops.rejectReason(plan.conEntity, i)` 要用它
			conEntity = entity,
			conFile = con.fileName,
		}
	end

	-- ★ 重建参数必须带上引擎内部键（如 `variant`），否则原版模块建造器会崩 ——
	--   见 getRebuildParams() 的说明。这里只覆盖 modules，其余原样保留。
	M.logEntryShapes("原生条目", params.modules)
	M.logEntryShapes("重建条目", newModules)
	local newParams = M.getRebuildParams(con)
	newParams.modules = newModules

	-- 回滚用：操作前的参数（同样只覆盖 modules，保证是"原样还原"）
	local rollbackParams = M.getRebuildParams(con)
	rollbackParams.modules = params.modules

	-- 生成重建提案（[待验证] 参数顺序按游戏自带的 cmd.d.tl）
	local proposal = safe(function()
		return api.engine.util.proposal.createProposalReplaceConstruction(entity, newParams, nil)
	end)
	if proposal == nil then
		return { ok = false, reason = "proposal_nil", report = report }
	end

	-- ★ E8（2026-10-08 定稿）：**不做悬浮预检**。实测路线全灭：
	--   · 引擎预演 makeProposalData 能跑但 PreProposalData 是 userdata 且预检结论与真实命令不符
	--     （预检 costs=0、无碰撞信号，真命令却被拒）；
	--   · octree 查询在 TF3 原始命中恒为 0（tealdef 里也没有 octreeSystem）；
	--   · buildProposal 路径（TF2 写法）在 TF3 不存在，命令参数也控不了弹框。
	--   现在的做法（备选方案）：**执行后反馈** —— apply 的 success=false 时
	--   ① 记录引擎给出的原因（resultProposalData.errorState.messages）；
	--   ② 播 CancelBuild 音效；③ 悬浮短暂变红（见 lastReject / rejectInfo）。

	local res = {
		ok = true, newParams = newParams, report = report,
		proposal = proposal,
		stationInfo = si, oldRange = { info_iMin = nil },
		-- ★ rev 79：把工具槽带出去 —— `apply` 里要根据它选音效
		--   （移除 = 游戏内"铲除轨道"音；插入/替换不变）。
		mode = mode,
		-- 事后校验 / 回滚需要的上下文
		rawEntity = opt.rawEntity,           -- 光标命中的实体（可能是 station，重建后仍可反查）
		conEntity = entity,                  -- 当时的 construction 实体
		conFile   = con.fileName,
		oldModules = params.modules,         -- 操作前的 modules（回滚用）
		rollback  = { entity = entity, params = rollbackParams },
	}
	return res
end

--- ★ 事后校验（只在"软越过槽位范围"时跑）：
--   重建后比一比「最靠外的模块 i」与「槽位末端」——
--   如果模块超出了槽位范围，说明那一列**没有槽位、被引擎静默丢掉了**。
--   此时：① 把观测到的槽位末端记为**确切硬上限**（以后精确预判、不再需要回滚）；
--         ② 发一个回滚提案，把车站还原成操作前的样子。
-- @return true = 检测到丢列（已尝试回滚）
function M.verifyAfterApply(planResult)
	local notice = planResult ~= nil and planResult.report ~= nil and planResult.report.softOvershoot
	if notice == nil then return false end

	-- 找重建后的 construction 实体（原始实体可能是 station，重建后仍能反查）
	local con = nil
	if planResult.rawEntity ~= nil then con = M.toConstructionEntity(planResult.rawEntity) end
	if con == nil and planResult.conEntity ~= nil and safe(api.engine.entityExists, planResult.conEntity) then
		con = planResult.conEntity
	end
	if con == nil then
		M.log("事后校验：拿不到重建后的建筑实体，本次跳过（若看到丢列请手动处理）")
		return false
	end

	local c = safe(api.engine.getComponent, con, api.type.ComponentType.CONSTRUCTION)
	if c == nil then return false end

	local slotIMin, slotIMax = M.stationLimits(c)
	local lo, hi = layout.occupiedRange(c.params and c.params.modules)
	M.log(string.format("[ASE] 事后校验: 模块 i∈[%s,%s] ｜ 槽位 i∈[%s,%s]",
		tostring(lo), tostring(hi), tostring(slotIMin), tostring(slotIMax)))

	local dropped = (hi ~= nil and slotIMax ~= nil and hi > slotIMax)
		or (lo ~= nil and slotIMin ~= nil and lo < slotIMin)
	if not dropped then return false end

	-- ① 学到确切硬上限：丢列之后，槽位末端就是硬上限
	local fname = tostring(c.fileName or planResult.conFile or "")
	if fname ~= "" then
		learnedLimits[fname] = { iMin = slotIMin, iMax = slotIMax }
	end
	M.log("!! 检测到丢列：该车站的硬宽度上限 = i " .. tostring(slotIMax) ..
		"（已记下，之后会直接拦下），开始回滚")

	-- ② 回滚
	local rb = planResult.rollback
	if rb == nil or rb.params == nil or rb.entity == nil then
		M.log("!! 回滚信息缺失，请手动恢复")
		return true
	end
	local proposal = safe(function()
		return api.engine.util.proposal.createProposalReplaceConstruction(rb.entity, rb.params, nil)
	end)
	if proposal == nil then
		M.log("!! 回滚提案生成失败，请手动恢复")
		return true
	end
	safe(function()
		api.cmd.sendCommand(
			api.cmd.makeWorldBuildProposalCmd(proposal, nil, false, true, false),
			function(cmd, ok2) M.log("回滚结果: success =", tostring(ok2)) end)
	end)
	return true
end

--- ★ 引擎拒绝记录（E8 碰撞提示的一部分）：
--   我们的内核只看得见 params.modules，看不见站外建筑 / 外部轨道连接 ——
--   这类冲突引擎会在执行提案时拒绝（success=false），表现为"点了没反应"。
--   把被拒的**车站实体**记下来（v0.22.0 起 key = 实体 id；此前按 fileName 记，
--   同款车站文件的新站会误报），下次悬浮时给玩家一句警示；成功执行后清除。
function M.apply(planResult, callback)
	if planResult == nil or planResult.proposal == nil then
		log("apply: 没有有效提案")
		return false
	end
	local fkey = tostring(planResult.conEntity)
	local ok = safe(function()
		api.cmd.sendCommand(
			api.cmd.makeWorldBuildProposalCmd(planResult.proposal, nil, false, true, false),
			function(cmd, success)
				log("apply 结果: success =", tostring(success))
				if success then
					lastReject[fkey] = nil
				else
					local reason, dump = extractRejectReason(cmd)
					markRejected(planResult.conEntity, planResult.report and planResult.report.atI, reason)
					log("!! 引擎拒绝了这次重建提案（本 mod 自己只拦宽度/重叠/数据契约三类，"
						.. "且拦截时悬浮会有红色提示；没有提示却没反应 = 引擎行为）")
					log("   引擎原因 = " .. tostring(reason))
					log("   resultProposalData ⇒ " .. tostring(dump))
				end
				M.playBuildSfx(success == true, planResult.mode)
				-- 只在"软越过槽位范围"时才事后校验（见 verifyAfterApply 的说明）
				local rolled = safe(function() return M.verifyAfterApply(planResult) end)
				if callback then callback(success, rolled == true) end
			end)
		return true
	end)
	return ok == true
end

-- ===== ★★ rev 86：车站复制（用户需求 2） ★★ ==================================
--
-- 【机制取证】「手持建筑 → 再点一次放下」这套东西，原版是用**建造 GUI 的建造器**
--   做的；mod 想自己走这条路要走 Blueprint 那套"载体 + react-replacement-config"
--   （见 docs/车站复制与宽度上限-可行性分析.md），代价与风险都很大。
--
--   这里走**引擎自己的 SimpleProposal 通道** —— 原版任务系统就是这么凭空造建筑的
--   （取证：`base/content/mission.zip!mission/tasks/utility/substitute_constructions.tl`
--    的 `useRefreshFn == false` 分支）：
--       local ce = api.type.SimpleProposal.ConstructionEntity.new()
--       ce.fileName = <construction 资源名>
--       ce.transf   = <Mat4f>
--       ce.params   = <params 表>
--       ce.playerEntity = api.engine.util.getPlayer()
--       local proposal = api.type.SimpleProposal.new()
--       proposal.constructionsToAdd = { ce }
--       api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, nil, true, false))
--   ⇒ **直接带上原车站的 fileName + params（含 modules）+ 变换**，引擎自己把整座
--     车站（含站台 / 轨道 / 站房）建出来，线路/站点/客货由 SimpleProposal 自己处理。
--   与 `createProposalReplaceConstruction` 共用同一条 `makeWorldBuildProposalCmd`
--   提交路径（`api/cmd.d.tl:961-962` 的两个重载）⇒ 失败原因 / 音效 / 回滚全部复用。
--
-- ⚠️ 已知留白（v1）：没有"幽灵预览"（原版建造 GUI 的预览是它的建造器提供的，
--   SimpleProposal 通道拿不到）⇒ 我们用**图钉 + 光标位置**表达落点，
--   真正的合法性由引擎在提交时判定（与插入/替换工具的"执行后反馈"同一策略）。

--- 已复制的车站（**模块级**，只在本次游戏会话里有效）。
--   字段 = { fileName, params, transf, name }
local clipStation = nil

--- 取"已复制的车站"（没有则 nil）。只读 —— 调用方不得就地改它。
function M.copyClip()
	return clipStation
end

function M.clearClip()
	clipStation = nil
end

--- 造一个"在世界空间平移 dx/dy/dz、其余（旋转/缩放）原样保留"的新变换。
--   ★ 列向量约定 ⇒ `new = transl(Δ) × old`（左乘平移量）。
--   取证：`api/type.d.tl:746-840` 的 Mat4f 全局记录 ——
--     `transl(Vec3f) : Mat4f` 造平移矩阵、`metamethod __mul` 是矩阵乘法、`clone` 复制。
--   两条独立路径：① `transl(Δ) * base`；② `clone(base)` + `setTransl`。
--   ⚠️ 全程 pcall：`api.type.Mat4f` 在极老的引擎版本上可能没有（本项目曾误判过），
--     拿不到时**宁可让复制失败也不要写一个错的变换**。
function M.translMat(dx, dy, dz, base)
	local Mt = api.type and api.type.Mat4f
	if Mt == nil or Mt.transl == nil or api.type.Vec3f == nil then return nil end
	local delta = safe(function() return api.type.Vec3f.new(dx, dy, dz) end)
	if delta == nil then return nil end
	local t = safe(function() return Mt.transl(delta) end)
	if t == nil then return nil end
	if base == nil then return t end

	local r = safe(function() return t * base end)
	if r ~= nil then return r end

	local c = safe(function() return Mt.clone(base) end)
	local o = safe(function() return Mt.getTransl(base) end)
	if c == nil or o == nil then return nil end
	local ox, oy, oz = v3(o)
	if ox == nil then return nil end
	local ok = pcall(function()
		Mt.setTransl(c, api.type.Vec3f.new(ox + dx, oy + dy, oz + dz))
	end)
	if ok then return c end
	return nil
end

--- 采集整座车站（车站复制工具**第一次点击**时调用）。
--   ★ 只读 `Component.Construction` 的三个字段（`api/engine.d.tl:289/306/308/311`）：
--       fileName（是什么建筑）· params（原样怎么建）· transf（在哪里 / 什么朝向）。
--   ★ params 必须走 `getRebuildParams`（native 全量打底 + record 覆盖）——
--     直接用 `con.params` 会丢掉引擎内部键（`variant` 之类），
--     而 C++ 侧 `lua::Table::Get` 缺键是**抛异常闪退**（v0.8.0 踩过）。
-- @return true, info | false, reason
function M.captureStation(entity)
	local con = safe(api.engine.getComponent, entity, api.type.ComponentType.CONSTRUCTION)
	if con == nil or con.transf == nil then return false, "no_params" end
	if type(con.fileName) ~= "string" or con.fileName == "" then return false, "no_params" end
	local params = M.getRebuildParams(con)
	if type(params.modules) ~= "table" then return false, "no_params" end

	clipStation = {
		fileName = con.fileName,
		params   = params,
		transf   = con.transf,
	}
	M.logAlways("clip-station-" .. tostring(con.fileName),
		"★ 车站复制：已复制 " .. tostring(con.fileName) ..
		"（模块 " .. tostring(layout.countTable(params.modules)) .. " 条）")
	return true
end

-- ===== ★★ rev 88：建造模板（「车站复制工具（第二种）」的载荷）★★ ================
--
-- 【为什么要另造一份数据】第一种复制走 `SimpleProposal`，params 里直接带 modules 表；
--   第二种要把车站交给**原版建造 GUI**，而原版 GUI 只认一条路：**建造模板**
--   （`MetaConstructionDesc.createTemplateScript` 的返回值）。取证见
--   `base/content/warehouses.zip!warehouses/warehouse.script.lua:42-53`：
--       createTemplateFn = function(captureParams, params)
--           local result = {}
--           result[EncodeSlotId(...)] = captureParams.initialModule
--           return { constructions = { { modules = result,
--                                        constructionFileName = "warehouse.con" } } }
--       end
--   原版**模块化车站**自己也是同一个格式（`modular_station.script.lua:107`），
--   而且它的轨道值是 `/trainstation___/infrastructure/track/simple/simple.street_template`
--   ⇒ **模板里的 modules 允许是 street_template**，引擎不会拿 moduleRep 去卡它。
--
-- 【三个字段的讲究】
--   · `constructionFileName`：写**绝对资源名**（原车站自己的 fileName），
--     于是连"带不带 .con 后缀"这件事都自动对齐。
--   · `modules`：值必须是**纯资源名字符串**。这是 createTemplateFn 的既定产出格式
--     （原版两份取证都是字符串），引擎拿到后会自己规范化成
--     `{ name = …, metadata = …, variant = … }`。
--   · `params`：**原样带上捕获到的 params（含 modules）**。
--     ⚠️ 这一条不能省 —— `modular_station.script.lua` 的 `updateFn` 真的读 `params.modules`：
--        :494  `for i, k in pairs(params.modules) do if k.metadata.track then …`
--        :858  `local year = params.year or 0`
--        且 `k.metadata.track / .platform / .cargo_platform` 是**必读字段**
--        ⇒ params.modules 必须是**规范化后的表条目**（带 metadata），不是字符串。
--        捕获值直接来自 `con.params_native` ⇒ 正是引擎自己写进去的形态，逐字照搬即可。
--   · `transf`：**单位阵**（同蓝图 mod）—— 位置交给建造器，跟着鼠标与旋转控件走；
--     若把原世界坐标写进去，建造器会把车站摆到"相对光标偏移原位置"的地方。
--
-- 【为什么不需要共享内存】这份模板最终由 `bg_copy2_menu.script.lua` 塞进
--   `builder.params.aseCopyTemplate`，而建造器会把 params **原样**交给载体的
--   `createTemplateFn(captureParams, params)` ⇒ 载荷完全走**数据通道**。
--   这很重要：`createTemplateFn` 跑在内容脚本 VM 里，读不到 GUI VM 的模块状态。

--- 车站的显示名（拿不到就 nil）。
--   用途：给「车站复制（第二种）」在建筑页里的那张卡片起名（玩家看得懂的名字）。
--   纯读、全程 pcall —— 名字只是锦上添花，读不到就走 `ase_copy2_card_name` 兜底。
function M.stationDisplayName(entity)
	local nm = safe(api.engine.getComponent, entity, api.type.ComponentType.NAME)
	if type(nm) == "table" and type(nm.name) == "string" and nm.name ~= "" then return nm.name end
	return nil
end

--- 建一座"未平移/未旋转"的变换（列主序 4×4，与 `api.type.Mat4f` 的默认构造等价）。
--   ⚠️ 每次都要**新建一张表**：建造器可能就地改它（蓝图 mod 也是每次都 `copy`）。
function M.newCopyTemplateTransf()
	return { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 }
end

--- 采集到的车站 → 建造模板。
-- @param clip 可选；缺省用 `M.copyClip()`（= `M.captureStation` 刚存下的那份）
-- @return template, nil, info  或  nil, reason
function M.buildCopyTemplate(clip)
	clip = clip or clipStation
	if type(clip) ~= "table" then return nil, "no_clip" end
	if type(clip.fileName) ~= "string" or clip.fileName == "" then return nil, "no_params" end
	local params = clip.params
	if type(params) ~= "table" then return nil, "no_params" end
	local modules = params.modules
	if type(modules) ~= "table" then return nil, "no_params" end

	-- ① 模板侧：模块值必须是**纯名字符串**（createTemplateFn 的既定格式）。
	--    顺手统计"变体不为 0"的条目 —— 字符串形态承载不了 variant，
	--    真出现（原版实测全是 0）时要在日志里留痕，免得事后"某几个模块换了样式"无从追。
	local names = {}
	local count, variantNonZero = 0, 0
	for slotId, entry in pairs(modules) do
		local name = layout.entryName(entry)
		if type(name) ~= "string" or name == "" then return nil, "bad_module" end
		names[slotId] = name
		count = count + 1
		if type(entry) == "table" and tonumber(entry.variant or 0) ~= 0 then
			variantNonZero = variantNonZero + 1
		end
	end
	if count == 0 then return nil, "no_modules" end

	-- ② 建造器侧的 params：**含 modules**（updateFn 要读，见上面的长注释）。
	local entryParams = {}
	for k, v in pairs(params) do entryParams[k] = v end

	local template = {
		constructions = {
			{
				constructionFileName = clip.fileName,
				modules = names,
				params = entryParams,
				transf = M.newCopyTemplateTransf(),
			},
		},
	}
	return template, nil, {
		moduleCount = count,
		variantNonZero = variantNonZero,
		file = clip.fileName,
	}
end

--- 把已复制的车站放到光标处（车站复制工具**第二次点击**时调用）。
--   @param wx, wy, wz 光标的世界坐标（wz 可为 nil ⇒ 沿用原车站的地面高度）
--   @return { ok, proposal } 或 { ok=false, reason }
function M.placeClip(wx, wy, wz, callback)
	local c = clipStation
	if c == nil then return { ok = false, reason = "no_clip" } end
	if wx == nil or wy == nil then return { ok = false, reason = "no_ground" } end
	if api.type == nil or api.type.SimpleProposal == nil or api.type.SimpleProposal.new == nil then
		M.log("车站复制：api.type.SimpleProposal 不可用 ⇒ 无法放置")
		return { ok = false, reason = "no_api" }
	end

	local ox, oy, oz = mathutil.mat4Translation(c.transf)
	if ox == nil then return { ok = false, reason = "no_transf" } end
	local dz = (wz ~= nil) and (wz - oz) or 0
	local ntf = M.translMat(wx - ox, wy - oy, dz, c.transf)
	if ntf == nil then
		M.log("车站复制：变换矩阵构造失败（api.type.Mat4f 不可用？）⇒ 已中止")
		return { ok = false, reason = "no_transf" }
	end

	local ce = safe(function() return api.type.SimpleProposal.ConstructionEntity.new() end)
	if ce == nil then return { ok = false, reason = "no_api" } end
	local okSet = pcall(function()
		ce.fileName = c.fileName
		ce.transf = ntf
		ce.params = c.params
		ce.playerEntity = api.engine.util.getPlayer()
	end)
	if not okSet then
		M.log("车站复制：构造 SimpleProposal.ConstructionEntity 失败（字段写入被拒）")
		return { ok = false, reason = "no_api" }
	end

	local proposal = safe(function()
		local p = api.type.SimpleProposal.new()
		p.constructionsToAdd = { ce }
		return p
	end)
	if proposal == nil then return { ok = false, reason = "proposal_nil" } end

	M.logAlways("place-station-" .. tostring(c.fileName),
		string.format("★ 车站复制：放置到世界坐标 (%.1f, %.1f, %.1f)，原地 = (%.1f, %.1f, %.1f)",
			wx, wy, wz or oz, ox, oy, oz))

	local sent = safe(function()
		api.cmd.sendCommand(
			api.cmd.makeWorldBuildProposalCmd(proposal, nil, false, true, false),
			function(cmd, success)
				log("车站复制 放置结果: success =", tostring(success))
				if not success then
					local reason, dump = extractRejectReason(cmd)
					log("!! 引擎拒绝了这次放置：" .. tostring(reason) .. " ⇒ " .. tostring(dump))
				end
				M.playBuildSfx(success == true, "copy")
				-- 放置成功即"用完这一次复制"（与原版放下建筑后退出放置状态一致）。
				if success == true then clipStation = nil end
				if callback then callback(success == true) end
			end)
		return true
	end)
	if sent ~= true then return { ok = false, reason = "proposal_nil" } end
	return { ok = true, proposal = proposal }
end

-- ===== ★★ rev 86：宽度上限修改（用户需求 3） ★★ ================================
--
-- 【为什么必须换资源】宽度上限是车站脚本里的**两个字面量局部变量**
--   （`modular_station.script.lua:504-505` 的 `backwardDist` / `forwardDist`），
--   不是资产属性、没有任何 API 可写 ⇒ 想扩宽只能换掉车站所用的那份脚本资源。
--   `createProposalReplaceConstruction(entity, params, newResName)` 的第三个参数
--   就是这把钥匙（文档："if nil, the same as the old one is used"）。
--
-- 【为什么模块不会散架】slotId 是**坐标**的函数（`addSlot`：id = base + 1000*i + 10*j），
--   我们只改 `forwardDist`（i 方向的上界）、`backwardDist` 保持 8（i 原点不变）、
--   长度锁死原版（j 原点不变）⇒ 原范围内所有 slotId **一字不变**，
--   `params.modules` 可以**逐字照搬**（详见 docs/车站复制与宽度上限-可行性分析.md）。
--
-- 【宽度 ↔ forwardDist 的换算】原版 backwardDist = 8、forwardDist = 15 ⇒ 宽度 25 格，
--   而槽位 i ∈ [-8, forwardDist+1] ⇒ 槽位最大 i = forwardDist + 1 ⇒
--     宽度 = forwardDist + 10        （8 + forwardDist + 2）
--   ⇒ forwardDist = 宽度 - 10。本 mod 内置的宽版车站照同一套换算。

--- 宽度 = forwardDist + 10（原版 8/15 ⇒ 25）。见上面的换算说明。
M.WIDE_WIDTH_OFFSET = 10
--- 本 mod 内置的宽版车站资源名**兜底候选**（依次尝试）。
--   ⚠️ 首选路径是下面 `M.wideStationResCandidates(con)` —— 它拿**原车站自己的 fileName**
--      把前缀换成我们的目录，于是连"资源名到底带不带 `.con` 后缀"这件事都自动对齐
--      （原车站的 fileName 一定和它的实际资源名同形）。这里只是万一推不出来时的兜底。
M.WIDE_STATION_RES = {
	"advanced_station_editor::/stations/rail/modular_station_wide/modular_station.con",
	"advanced_station_editor::/stations/rail/modular_station_wide/modular_station",
}
--- 我们内置宽版车站所在的目录（换资源时只替换这一段前缀）。
M.WIDE_STATION_DIR = "advanced_station_editor::/stations/rail/modular_station_wide/"

--- 这个资源名在引擎里真的存在吗？（`constructionRep` = 建筑资源仓库）
--   为什么要它：`createProposalReplaceConstruction` 即便资源名写错**也可能照样返回一个提案对象**
--   （错误要到命令执行时才暴露）⇒ 不能靠"proposal ~= nil"来挑资源名，必须先问仓库。
--   拿不到仓库（极老引擎 / 离线）⇒ 返回 nil = "不知道"，调用方退回"依次试"。
function M.constructionResExists(res)
	if res == nil or type(res) ~= "string" or res == "" then return false end
	if api.res == nil or api.res.constructionRep == nil
		or api.res.constructionRep.find == nil then return nil end
	local ok, id = pcall(function() return api.res.constructionRep.find(res) end)
	if not ok or id == nil then return false end
	if type(id) == "number" then
		-- find 有时对"找不到"返回 0 / -1；再用 get 确认一次。
		if id <= 0 then return false end
		if api.res.constructionRep.get ~= nil then
			local ok2, desc = pcall(function() return api.res.constructionRep.get(id) end)
			if not ok2 then return nil end
			if desc == nil then return false end
		end
	end
	return true
end

--- 由**原车站自己的资源名**推出我们内置宽版的资源名候选（首选在最前）。
--   例：原版客运站 = `::/stations/rail/modular_station/modular_station.con`
--       ⇒ 我们 = `advanced_station_editor::/stations/rail/modular_station_wide/modular_station.con`
--   推不出来的部分用静态兜底候选补齐（永远至少 2 个候选）。
function M.wideStationResCandidates(con)
	local out, seen = {}, {}
	local function push(r)
		if type(r) == "string" and r ~= "" and not seen[r] then
			seen[r] = true
			out[#out + 1] = r
		end
	end
	local base = (con ~= nil) and con.fileName or nil
	if type(base) == "string" then
		-- 取最后一段文件短名（如 `modular_station.con` / `modular_station`）
		local tail = base:match("([^/]+)$")
		if tail ~= nil and tail ~= "" then push(M.WIDE_STATION_DIR .. tail) end
	end
	for _, r in ipairs(M.WIDE_STATION_RES) do push(r) end
	return out
end


--- ★★ rev 87：**已知资源 → 宽度上限**对照表（只放确证过的）。
--
--   为什么必须有这张表（用户实测反馈，2026-10-15）：
--     旧实现拿**车站实例的槽位范围**反推上限（`hi + 9`）。但槽位只覆盖"有模块或紧邻模块"的列
--     ⇒ hi 永远 ≈ 最右占用列 + 1 ⇒ 读数变成"用了几列 + 9"：
--         · 3 条轨的原版车站 ⇒ 读数 **13**（用户："原版上限应该是 25 格，13 格是怎么读出来的？"）
--         · 铺到 i=30 的宽站 ⇒ 读数 **39**
--     两者都与资源真正的上限（25 / 40 / 45…）毫无关系。
--   ⇒ 真值只有两个来源：① 我们换过资源时写在 `params.aseForwardDist`；
--                         ② 资源自己的脚本常数（原版 = backwardDist 8 / forwardDist 15 ⇒ 25 格）。
function M.stationResKey(con)
	local f = con ~= nil and con.fileName or nil
	if type(f) ~= "string" or f == "" then return nil end
	return (f:gsub("%.con$", ""))
end

--- 资源短名后缀 → 宽度上限。用"后缀匹配"而不是全等，避开 `.con` 后缀的写法差异。
--   ⚠️ **必须同时锚定 base 命名空间前缀 `::/`**（2026-10-15 单测抓到的真 bug）：
--     宽版车站的资源名是 `bigger_stations::/stations/rail/modular_station/modular_station`
--     —— 它的**后缀与原版逐字相同**，只做后缀匹配会把宽版车站（可以到 40/45/99 格）
--     也判成 25 ⇒ 悬浮提示与换资源判据全错。加 `prefix` 后只有 base 原版资源命中。
M.RES_WIDTH_LIMIT_SUFFIX = {
	-- 原版模块化车站资源（base 命名空间）：backwardDist 8 / forwardDist 15 ⇒ 宽度 25
	{ prefix = "::/", suffix = "/stations/rail/modular_station/modular_station", width = 25 },
}

--- ★★ rev 99：第三方车站的宽度上限**来源表**（只放能确证的）。
--
--   为什么需要（用户 2026-11-07 实测反馈）：
--     用「Bigger Stations」建的车站，宽度上限显示 19；加几个站台后变 27 —— 它跟着**用了多少列**走，
--     跟真实上限（40）毫无关系。原因与 rev 87 修原版时一模一样：那张表只认识 base 原版；
--     third-party 车站落到"槽位范围反推下界"分支，而槽位同样只给"有模块或紧邻模块"的列建
--     （`bigger_stations/.../modular_station.script.lua:852` 与 base 同构）⇒ 推不出上限。
--
--   ⇒ 这类 mod 的宽度是**它自己的 mod 参数**决定的，直接问引擎要：
--     `api.engine.config.getModParams()` → `{ [modId] = { [paramKey] = value } }`
--     （用法与 bigger_stations 自己的 `BG_fromModParams()` 逐字同源，见其脚本 :92-103）。
--   值口径也照抄它的 `BG_widthFromRaw`：可能是宽度本身（40..99 且 5 的倍数），
--   也可能是 mod.json `values` 的 1-based 下标（13 档：40,45,…,95,99）。
M.THIRD_PARTY_WIDTH = {
	{
		prefix = "bigger_stations::",
		suffix = "/stations/rail/modular_station/modular_station",
		modId = "bigger_stations",
		key = "bgWidth",
	},
}

--- 40..99 步长 5、末档 99 的档位换算（与 bigger_stations 的 `BG_WIDTH_TABLE` 一致）。
--   ⚠️ 下标 1..13 与宽度 40..99 **不重叠**（1..13 都 < 40）⇒ 两种形态不会互相误判。
local function widthFromModRaw(v)
	v = tonumber(v)
	if v == nil then return nil end
	if v >= 40 and v <= 99 and v % 5 == 0 then return v end
	-- ★ 99 不是 5 的倍数 ⇒ 上面那条会漏掉"宽度本身就填 99"的形态。
	--   必须与 bigger_stations 的 `BG_widthFromRaw` 逐字同源（它也有这一条），
	--   否则玩家把宽度拉到最大档时我们读不出值、退回"至少 N 格"的下界。
	if v == 99 then return 99 end
	if v >= 1 and v <= 13 then
		if v >= 13 then return 99 end
		return 40 + 5 * (v - 1)
	end
	return nil
end

local modParamsCache = nil

--- 读某个 mod 的参数表（成功才缓存 —— 读失败可能只是配置还没就绪）。
local function modParamsOf(modId)
	if type(modId) ~= "string" then return nil end
	if modParamsCache == nil then
		if api.engine == nil or api.engine.config == nil
			or api.engine.config.getModParams == nil then
			return nil
		end
		local ok, all = pcall(function() return api.engine.config.getModParams() end)
		if not ok or type(all) ~= "table" then return nil end
		modParamsCache = all
	end
	local t = modParamsCache[modId]
	if type(t) ~= "table" then return nil end
	return t
end

--- 第三方车站资源 → 宽度上限（读它自己的 mod 参数）。认不出 / 读不到 ⇒ nil。
--   @param key `M.stationResKey(con)`（已去 `.con` 后缀）
function M.thirdPartyWidthLimit(key)
	if type(key) ~= "string" then return nil end
	for _, rec in ipairs(M.THIRD_PARTY_WIDTH) do
		local okPrefix = (rec.prefix == nil) or (key:sub(1, #rec.prefix) == rec.prefix)
		local okSuffix = (rec.suffix == nil)
			or (#key >= #rec.suffix and key:sub(-#rec.suffix) == rec.suffix)
		if okPrefix and okSuffix then
			local params = modParamsOf(rec.modId)
			local w = nil
			if params ~= nil then w = widthFromModRaw(params[rec.key]) end
			M.logOnce("tp-width-" .. tostring(rec.modId) .. "-" .. tostring(w),
				string.format("[ASE] 第三方车站宽度: %s → %s%s",
					tostring(key), tostring(w),
					(params == nil) and "（读不到该 mod 的参数，回落槽位下界）" or ""))
			return w
		end
	end
	return nil
end

--- 车站**当前的宽度上限**（格）。
--   ★ 判据优先级（rev 87 重写）：
--     ① `params.aseForwardDist` 存在 ⇒ 这是**我们自己换过资源**的车站，唯一权威 ⇒ 返回 + 10
--     ② 资源短名命中 `M.RES_WIDTH_LIMIT_SUFFIX` ⇒ 用表里的值（原版 25）
--     ③ 都没有 ⇒ 退回槽位范围推出来的**下界**（`hi + 9`），并标 `exact = false`
--   ⚠️ ③ 只是兜底：它给出的是"至少这么宽"，用于显示；判据本身（widenCheck 的 need）不依赖它。
--   @param con 组件表**或**实体 id（见 M.conOf）
--   @return width, exact
function M.stationWidthLimit(con)
	con = M.normalizeCon(con)          -- ★ rev 89：温和归一化（失败时保留原值）
	if con == nil then return nil end

	local fd = con.params and tonumber(con.params.aseForwardDist)
	if fd ~= nil and fd > 0 then
		return fd + M.WIDE_WIDTH_OFFSET, true
	end

	local key = M.stationResKey(con)
	if key ~= nil then
		for _, rec in ipairs(M.RES_WIDTH_LIMIT_SUFFIX) do
			local s, p = rec.suffix, rec.prefix
			local okSuffix = (#key >= #s) and (key:sub(-#s) == s)
			local okPrefix = (p == nil) or (key:sub(1, #p) == p)
			if okSuffix and okPrefix then return rec.width, true end
		end
		-- ★ rev 99：第三方已知资源（宽度来自它自己的 mod 参数）
		local tp = M.thirdPartyWidthLimit(key)
		if tp ~= nil then return tp, true end
	end

	local _, hi = M.stationLimits(con)
	if hi == nil then return nil end
	return hi + M.WIDE_WIDTH_OFFSET - 1, false
end

--- 车站**当前占用**的列数（最左到最右，含跨格）。
function M.stationUsedColumns(modules)
	local lo, hi = layout.occupiedRange(modules)
	if lo == nil or hi == nil then return 0 end
	return hi - lo + 1
end

--- 宽度上限修改：体检（悬浮提示与点击执行共用同一套判据 —— 单一来源）。
--
-- 【判据（唯一一条）】用户 2026-10-15 晚间两轮拍板后的最终口径：
--   「当前车站宽度大于要修改的宽度上限时，才不允许修改」，且
--   ★★「当前车站宽度」必须把**站房那侧全额算上**（用户原话）：★★
--     站房是基础建筑的一部分，恒占 i ∈ [-8, -1]（backwardDist = 8），不随模块增删而消失
--     ⇒ 真实车站宽度 = 最右占用列 hi + backwardDist(8) + 1（第 0 列）= **hi + 9**。
--     （与 lo 无关 —— 站房恒在；模块就算被平移进 i<0，最左端也还是站房的 -8。）
--   ⇒ need = max(used, hi + WIDE_WIDTH_OFFSET - 1) = max(used, hi + 9)。
--     used ≤ hi + 9 恒成立（槽位最左只到 -8 ⇒ used = hi-lo+1 ≤ hi+9），
--     max 只是防御（万一有 mod 把模块挪到 -8 以左）。
--   need > 目标 ⇒ 拦（widen_too_narrow）：变窄后超出新槽位范围的模块会被引擎
--   **静默丢弃**（不是报错、是悄悄没了）。
--   ★★ rev 89 曾有的判据 ①（「当前上限 > 目标」就拦）已按用户 2026-10-15 实测反馈**删除**：
--     它把「已用 20 列、上限 40 ⇒ 想改 30」这种无害收窄也拦死了（stdout.txt 实锤：
--     widen_too_narrow（当前上限=40 已用列=20 目标=30））。
--     收窄上限只要模块装得下（need ≤ 目标）就放行。
-- @return { ok, reason, currentWidth, exact, targetWidth, used, need, hi }
-- @param con 组件表**或**实体 id（见 M.conOf）—— 悬浮侧只有实体 id。
function M.widenCheck(con, targetWidth)
	con = M.normalizeCon(con)          -- ★ rev 89：温和归一化（失败时保留原值）
	local w = tonumber(targetWidth)
	if w == nil then return { ok = false, reason = "no_target" } end
	local cur, exact = M.stationWidthLimit(con)
	local modules = (con ~= nil and con.params) and con.params.modules or nil
	local lo, hi = layout.occupiedRange(modules)
	local used = M.stationUsedColumns(modules)
	local need = math.max(used, (hi or 0) + M.WIDE_WIDTH_OFFSET - 1)
	if need > w then
		-- 真实车站宽度（hi + 9，站房侧全额计入）> 目标 ⇒ 阻止 + 红色提示 + 失败音效
		return { ok = false, reason = "widen_too_narrow", currentWidth = cur, exact = exact,
			targetWidth = w, used = used, need = need, hi = hi, lo = lo }
	end
	return { ok = true, currentWidth = cur, exact = exact,
		targetWidth = w, used = used, need = need, hi = hi, lo = lo }
end

--- 宽度上限修改：生成换资源提案。
--   ★ 只改**一个新键** `aseForwardDist`（车站脚本的 slot 循环直接读它），
--     其余参数（含 modules / year / tracks / length / trackType / catenary）**原样照搬**
--     ⇒ "在已有模块不变的情况下"换资源。
--   ★ 长度锁死原版：不写 `stationYMin/Max`（那是原版共享模块的全局值，见下）。
--   ★ `params.modules` 用 `getRebuildParams` 的全量打底版本（native 键不能丢）。
--   ⚠️ 第一个参数必须是**实体 id**（要直接喂给 `createProposalReplaceConstruction`），
--      **不是组件表** —— 组件表由 `M.conOf` 在内部取。
--      若误传组件表：`getComponent(表)` 会失败 ⇒ 返回 `no_params` + 一条日志，不会闪退。
--- 读 base 共享模块 `trainstationutil` 里的车站 j 边界（rev 100，用户 2026-11-07）。
--
--   为什么必须读它：车站脚本的 `jMin/jMax` 是在 `data()` 里**捕获一次**的 upvalue，
--   之后 `bigger_stations` 改写全局也影响不到已加载的脚本；而站房生成
--   `trainstationutil.MakeMainBuildingModule` 又**直接读全局**（base 的
--   `trainstationutil.lua:325-326`）⇒ 想"钉住长度"，参数与全局必须一起拿到。
--
--   离线单测 / 模块不可用 ⇒ 返回 nil（调用方跳过，保持旧行为）。
function M.sharedStationRange()
	local ok, util = pcall(function() return require("::/stations/rail/trainstationutil.lua") end)
	if not ok or type(util) ~= "table" then return nil, nil end
	local lo, hi
	pcall(function() lo = tonumber(util.stationYMin) end)
	pcall(function() hi = tonumber(util.stationYMax) end)
	if lo == nil or hi == nil then return nil, nil end
	return lo, hi
end

--- bigger_stations 的长度档位（米）→ 车站 j 边界（rev 101）。
--   它的 `BG_LENGTH_TABLE`：840 起、步长 160、11 档（840,1000,…,2280,2440），
--   格数 = 米 / 40（21,25,…,61），边界对称 ⇒ half = (格数 - 1) / 2。
--   与 `M.widthFromBgRaw` 同一套"值可能是米数、也可能是 1-based 下标"的口径。
local function jRangeFromBgLength(v)
	v = tonumber(v)
	if v == nil then return nil end
	local meters
	-- ★ 形式 A（已经是米数）：判据必须是 `(v - 840) % 160 == 0`，
	--   因为 840/1000/1160… 全部 ≡ 40 (mod 160)，写成 `v % 160 == 0` **永远不成立**
	--   ⇒ 米数形态会被漏掉、退回"模块实际范围"（长度被截短）。与 bigger_stations 的
	--   `BG_maxLengthFromRaw` 逐字同源。
	if v >= 840 and v <= 2440 and (v - 840) % 160 == 0 then
		meters = v
	elseif v >= 1 and v <= 11 then
		meters = 840 + 160 * (v - 1)
	end
	if meters == nil then return nil end
	local cells = math.floor(meters / 40 + 0.5)
	if cells < 1 then return nil end
	local half = math.floor((cells - 1) / 2)
	return -half, half
end

--- 某资源是否属于 bigger_stations（宽度/长度都由它自己的 mod 参数决定）。
local function isBgStation(key)
	return type(key) == "string" and key:find("^bigger_stations::") ~= nil
end

--- **原车站真实的 j 边界**（换资源时钉住用，rev 101）。
--
--   ★ 为什么不能只读共享 `trainstationutil`（rev 100 的教训，2026-11-07 实测）：
--     那两个字段只在"某个车站执行 updateFn"时才被写；**读档恢复车站不会跑 updateFn**
--     ⇒ 新会话里它一直是 base 的初始 ±10，与这座车站的实际长度无关。
--     实测日志：`钉住长度边界 j∈[-10,10]（21 格）`，而车站实际是 61 格 ⇒ 换资源后长度被截断。
--
--   优先级（能确证一个就够）：
--     ⓪ 车站 params 里已经有 aseJMin/aseJMax（二次换资源 / 只改宽度）⇒ 直接沿用
--     ① base 原版资源 ⇒ 写死 ±10（与 `trainstationutil.lua:294` 的初始值一致）
--     ② bigger_stations ⇒ 按它自己的 `bgMaxLength` 参数换算（唯一权威）
--     ③ 其他第三方 ⇒ 车站**实际用到**的 j 范围（至少不会丢已有模块）
--     ④ 都不行 ⇒ 共享值（尽力而为）
function M.sourceStationRange(con)
	local key = M.stationResKey(con)

	-- ⓪ 已经钉过（二次换资源 / 只是改宽度）⇒ 沿用原值，绝不重新推导 —— 否则
	--    第③步会把它退化成"模块实际范围"，站房侧翼等又要重新丢一次。
	if con ~= nil and con.params ~= nil then
		local pjMin = tonumber(con.params.aseJMin)
		local pjMax = tonumber(con.params.aseJMax)
		if pjMin ~= nil and pjMax ~= nil and pjMax > pjMin then
			return pjMin, pjMax, "params"
		end
	end

	if key ~= nil and key:sub(1, 3) == "::/" then
		return -10, 10, "base"
	end

	if isBgStation(key) then
		local params = modParamsOf("bigger_stations")
		local lo, hi = nil, nil
		if params ~= nil then lo, hi = jRangeFromBgLength(params["bgMaxLength"]) end
		if lo ~= nil then return lo, hi, "bg-length" end
	end

	if con ~= nil and con.params ~= nil then
		local _, info = layout.read(con.params.modules)
		if info ~= nil and info.jMin ~= nil and info.jMax ~= nil then
			return info.jMin, info.jMax, "modules"
		end
	end

	local lo, hi = M.sharedStationRange()
	if lo ~= nil then return lo, hi, "shared" end
	return nil, nil, nil
end

function M.planWiden(entity, targetWidth, opt)
	opt = opt or {}
	local con = M.conOf(entity)
	if con == nil or con.params == nil then
		return { ok = false, reason = "no_params" }
	end
	local chk = M.widenCheck(con, targetWidth)
	if not chk.ok then
		chk.conEntity = entity
		return chk
	end

	local newParams = M.getRebuildParams(con)
	newParams.modules = con.params.modules
	newParams.aseForwardDist = chk.targetWidth - M.WIDE_WIDTH_OFFSET

	-- ★★ rev 100/101（用户 2026-11-07）：把**原车站真实的 j 边界**钉进参数。
	--   背景：`jMin/jMax` 在车站脚本 `data()` 里从 `trainstationutil` 捕获一次，
	--   之后别人的改写影响不到它；而我们的宽版脚本**从不写全局** ⇒ 换资源后
	--   槽位范围不包含原车站用到的 j ⇒ 超出的模块被引擎**静默丢弃**。
	--   ★ rev 101 修正：**不能读共享值** —— 读档不跑 updateFn，共享值一直是 base 初始 ±10。
	--   改为按原车站资源推导（`M.sourceStationRange`：base=±10 / bigger_stations=按长度参数 /
	--   其他=模块实际范围）。读不到 ⇒ 不写，保持旧行为（老存档兼容）。
	local sjMin, sjMax, sjSrc = M.sourceStationRange(con)
	if sjMin ~= nil and sjMax ~= nil and sjMax > sjMin then
		newParams.aseJMin = sjMin
		newParams.aseJMax = sjMax
		M.logOnce("widen-jrange-" .. tostring(sjMin) .. "-" .. tostring(sjMax) .. "-" .. tostring(sjSrc),
			string.format("[ASE] 宽度上限修改：钉住长度边界 j∈[%s,%s]（%d 格，来源=%s）",
				tostring(sjMin), tostring(sjMax), sjMax - sjMin + 1, tostring(sjSrc)))
	end

	-- ★ 内置宽版资源：先问资源仓库"哪个名字真的存在"，再生成提案。
	--   ⚠️ 不能只看 `proposal ~= nil` 挑名字 —— 名字写错时它**照样可能返回提案对象**，
	--      错误要到命令执行时才暴露（那样就成了"点了没反应"）。
	local cands = M.wideStationResCandidates(con)
	local chosen, proposal, tried = nil, nil, {}
	for _, res in ipairs(cands) do
		local exists = M.constructionResExists(res)
		tried[#tried + 1] = tostring(res) .. "=" .. tostring(exists)
		if exists ~= false then
			local p = safe(function()
				return api.engine.util.proposal.createProposalReplaceConstruction(entity, newParams, res)
			end)
			if p ~= nil then
				proposal, chosen = p, res
				if exists == true then break end     -- 仓库确认过的优先，直接收工
			end
		end
	end
	M.logOnce("widen-res-" .. tostring(chosen),
		"宽度上限修改：生效的宽版资源 = " .. tostring(chosen) ..
		"（候选：" .. table.concat(tried, " ") .. "）")
	if proposal == nil then
		return { ok = false, reason = "proposal_nil", conEntity = entity, tried = tried }
	end

	local rollbackParams = M.getRebuildParams(con)
	rollbackParams.modules = con.params.modules

	local report = {
		ok = true, action = "widen",
		currentWidth = chk.currentWidth, currentExact = chk.exact,
		targetWidth = chk.targetWidth,
		used = chk.used, need = chk.need, hi = chk.hi,
		shift = 0, kind = nil, res = chosen, oldRes = con.fileName,
	}
	return {
		ok = true, mode = "widen", proposal = proposal, newParams = newParams, report = report,
		conEntity = entity, conFile = con.fileName,
		rawEntity = opt.rawEntity,
		oldModules = con.params.modules,
		rollback = { entity = entity, params = rollbackParams },
	}
end


--
-- 【为什么要做】此前 describe()/reasonText()/列标签都是硬编码中文 ⇒ **英文玩家看到中文**。
--   现在统一走 `_()`（gettext），文案在 `strings.json` 里三语齐备；
--   `_()` 取不到（离线单测 / 漏配 key）时退回下面这张**中文兜底表**，绝不显示裸 key。
--
-- 【实现要点】
--   · `tr(key, ...)` = 取本地化串 + `string.format` 填参，全部包 pcall（bg_ops 是被
--     require 进来的模块，离线单测里没有全局 `_` ⇒ 不能裸调）。
--   · gettext 对**不存在的 key** 会原样返回 msgid ⇒ 用 `s == key` 识别"未命中"再走兜底。
--   · **运行时**才调 `_()`（每帧 onHover），不是载入期 ⇒ 语言一定已确定。
--   · 占位符用 `%d` / `%s`（printf 风格）：中英文语序不同，格式串各自写，位置由 format 决定。
local TEXT_FALLBACK = {
	ase_col_label      = "第%d列",
	ase_col_current    = "当前列",
	ase_desc_insert    = "新增%s",
	ase_desc_replace   = "替换为%s",
	ase_desc_remove    = "移除该列",
	ase_desc_shift     = "，剩余轨道将平移%d格",
	ase_desc_noshift   = "（无移位）",
	ase_desc_drop      = "；将拆除 %d 个站房部件",
	ase_not_possible   = "不可执行：",
	ase_detail_max     = "（本列会到 i=%d，上限 i=%d）",
	ase_detail_min     = "（本列会到 i=%d，下限 i=%d）",
	ase_detail_beyond  = "（本列会到 i=%d，已超出可用范围）",
	ase_mod_track      = "轨道",
	ase_mod_pax        = "客运站台",
	ase_mod_cargo      = "货运站台",
	ase_mod_generic    = "站台",
	ase_mod_other      = "模块",
	ase_r_width_limit  = "超出车站可用宽度",
	ase_r_width_max    = "超出设定的最大横向格（可在参数面板放宽或设为自动）",
	ase_r_width_min    = "超出最左可用位置",
	ase_r_overlap      = "会与货运站台的第二格重叠 —— 已阻止（否则游戏会闪退）",
	ase_r_contract     = "内部数据校验失败，已中止",
	ase_r_no_modules   = "这里不是模块化车站",
	ase_r_no_j_range   = "车站没有可用的纵向范围",
	ase_r_proposal_nil = "引擎拒绝了这次重建提案",
	ase_r_no_params    = "读不到车站参数",
	ase_r_unknown_kind = "未知的列类型",
	ase_r_no_module    = "这里没有可替换的模块",
	ase_r_no_asset     = "设置窗口里还没有选中要替换成的模块",
	-- ★ rev 87：孤立轨道段（引擎那边是 fatal assert ⇒ 必须拦在提交之前）
	--   ⚠️ 必须写成**一行字面量**：守卫 0m（check_text_fallback.py）按"键 = 字面量"解析，
	--      用 `..` 拼接会被它当成"值只有前半段"⇒ FAIL（实测踩过）。
	-- ★ rev 89 定案（用户 2026-10-15 拍板方案 B：孤立轨道段一律拦下）。
	--   ⚠️ 必须写成**一行字面量**：守卫 0m（check_text_fallback.py）按"键 = 字面量"解析，
	--      用 `..` 拼接会被它当成"值只有前半段"⇒ FAIL（实测踩过）。
	--   显示时前面会拼上 `ase_not_possible`（"不可执行："）⇒ 完整文案 =
	--   "不可执行：该行为可能导致游戏闪退，请手动替换"（用户原话的标点走管线拼接）。
	ase_r_lone_track   = "该行为可能导致游戏闪退，请手动替换",
	-- ★ 车站复制工具（rev 86）
	ase_hint_copy_station = "请向鼠标移动至需要复制的车站",
	ase_hint_copy_it      = "点击后复制该车站",
	ase_hint_copy_place   = "点击后放置该车站",
	ase_hint_copy_moved   = "光标不在可用地面上，请把鼠标移到地面上",
	-- ★ 宽度上限修改工具（rev 86）
	--   ⚠️ 参数名：rev 86 曾照抄用户原文的错别字「宽度上线」，**rev 87 用户明确要求改成
	--      「宽度上限」**（该约定已撤销 ⇒ 明显的错别字要主动改正）。
	ase_widen_name            = "宽度上限",
	ase_hint_widen_station    = "请向鼠标移动至需要扩宽的车站",
	ase_hint_widen_it         = "当前车站宽度上限为%d，点击后将宽度上限修改为%d格",
	ase_hint_widen_already    = "当前车站宽度上限已经是%d格",
	ase_widen_refuse          = "设置的宽度上限小于当前车站宽度",
}

--- 取本地化文案（内部帮助函数）。`...` 是给格式串的参数。
local function tr(key, ...)
	local ok, s = pcall(function() return _(key) end)
	if not ok or type(s) ~= "string" or s == "" or s == key then
		s = TEXT_FALLBACK[key] or key          -- 离线 / 漏配 key ⇒ 中文兜底，绝不裸显 key
	end
	if select("#", ...) > 0 then
		local ok2, out = pcall(string.format, s, ...)
		if ok2 then return out end
	end
	return s
end

--- 模块类型 → 本地化"模块名"（纯函数 ⇒ 可离线单测）。
--   kind 就是 plan 的 opt.kind（= 参数面板里选中的模块类型，见 bg_layout.M.SPAN 的同名字典）。
--   未知/缺失一律降级成"模块"，绝不返回 nil。
local KIND_KEY = {
	track            = "ase_mod_track",
	platform_pax     = "ase_mod_pax",
	platform_cargo   = "ase_mod_cargo",
	platform_generic = "ase_mod_generic",
}
function M.kindText(kind)
	if kind == nil then return tr("ase_mod_other") end
	return tr(KIND_KEY[tostring(kind)] or "ase_mod_other")
end

--- 列标签（纯函数 ⇒ 可离线单测）：把**内部列号 i** 换成**面向玩家的"第 N 列"**。
--   基准 = 车站当前**最左占用列**（`iMin`）⇒ 第 iMin 列显示为"第 1 列"（用户已确认用这套）。
--   ★ 为什么要换算：i 是内部坐标，可以为**负数**（实测有 i=-2 的站房列），
--     直接显示 `i=-2` 对玩家没有意义；而按最左端 1-based 编号符合直觉。
--   ⚠️ 列号会随插入/替换变化（车站整体长度会变），所以它是"当前这一刻"的编号。
--   @param i 内部列号  @param iMin 车站当前最左占用列（nil / 非数 ⇒ 按基列 0 处理，即显示 `i+1`）
function M.columnLabel(i, iMin)
	if i == nil then return tr("ase_col_current") end
	local base = tonumber(iMin)
	if base == nil then base = 0 end
	return tr("ase_col_label", (tonumber(i) or 0) - base + 1)
end

--- ★★ 整体平移量（纯函数 ⇒ 可离线单测；v0.47.0 用户要求改统计口径）。
--   旧的 `shiftedCount` 是"被移动的模块**条目**总数"（每一行 j 各算一次 ⇒ 会出现 6、13 这种数），
--   对玩家毫无意义。玩家想知道的是**整个车站会被推出去多远**：
--     · 插入 ⇒ 右移 = **新列的宽度**（轨道/客运站台 1 格、货运站台 2 格）；
--       若是"填进旁边的空列"（absorbed）⇒ 右侧根本没动 ⇒ **0**。
--     · 替换 ⇒ 右移 = **新宽 − 旧宽**（带符号；变窄为负 ⇒ 玩家看到的是"平移 N 格"，N 取绝对值，
--       方向词按用户选择**不写**）。
--   ⚠️ 内核的 `report.shiftedCount` **原样保留**（test_layout 大量断言它，且日志诊断有用），
--     这里只是**新增** `report.shift`，describe 只看 shift。
--   @param mode   "insert" | "replace"
--   @param report 布局内核的 report（用 absorbed / newSpan / oldSpan）
--   @param kind   模块类型（查 span 用）
--   ⚠️ v0.48.0 修正：**替换也有"空列吸收"** —— 用户实测：把第 3 列（1 格）换成货运站台（2 格），
--     而第 4 列整列空 ⇒ 内核直接占用、右侧不动（`planReplace` 里 absorbed 时 delta=0），
--     但本函数此前只算 `newSpan - oldSpan = 1` ⇒ 文案谎报"会平移 1 格"。
--     现在**两种模式都先看 absorbed**（内核的吸收判据 = "需要的那些右侧列**整列皆空**"）。
function M.wholeShift(mode, report, kind)
	local r = report or {}
	if mode == "module" then
		-- ★ 单模块替换：内核已经算好带符号的 shift（0 = 直接占用右侧空格，不平移）
		return tonumber(r.shift) or 0
	end
	if r.absorbed then return 0 end            -- 插入 / 替换都可能有：右侧整列空 ⇒ 直接占用
	if mode == "remove" then
		-- ★ rev 75：移除 = 右侧剩余列向左补齐 ⇒ 整体平移 = -列宽（货运站台 ⇒ -2）
		return -(tonumber(r.span) or 1)
	end
	if mode == "insert" then
		local span = (layout.SPAN ~= nil and layout.SPAN[kind]) or 1
		return span
	end
	return (r.newSpan or 1) - (r.oldSpan or 1)
end

--- 失败原因 → 给玩家看的话术（onHover 提示 / 日志都用它）。
local REASON_KEY = {
	over_width_limit = "ase_r_width_limit",
	over_width_max   = "ase_r_width_max",
	over_width_min   = "ase_r_width_min",
	overlap          = "ase_r_overlap",
	entry_contract   = "ase_r_contract",
	no_modules       = "ase_r_no_modules",
	no_j_range       = "ase_r_no_j_range",
	proposal_nil     = "ase_r_proposal_nil",
	no_params        = "ase_r_no_params",
	unknown_kind     = "ase_r_unknown_kind",
	no_module_here   = "ase_r_no_module",
	no_asset         = "ase_r_no_asset",
	lone_track       = "ase_r_lone_track",
	widen_too_narrow = "ase_widen_refuse",
}
function M.reasonText(reason)
	if reason == nil then return "" end
	local s = tostring(reason)
	local key = s:match("^([^:]+)") or s          -- "unknown_kind:xxx" ⇒ 取冒号前
	local k = REASON_KEY[key]
	if k ~= nil then return tr(k) end
	return s                                      -- 未知原因原样返回（不误截断）
end

--- 把 report 变成给玩家看的短提示（onHover 用）。
--   ★ v0.46/0.47（用户定稿）：`head + "｜" + describe`；
--     describe = 「做了什么 + 车站会被怎么影响」，模块名取自参数面板选中的类型。
--     · 插入：`新增轨道，剩余轨道将平移 1 格`；填进空列（无移位）⇒ `新增轨道（无移位）`。
--     · 替换：`替换为货运站台，剩余轨道将平移 1 格`；宽度不变 ⇒ **只写前半句**。
--     · 站房拆除（用户指定保留）：追加 `；将拆除 N 个站房部件`。
function M.describe(planResult)
	if planResult == nil then return "" end
	if not planResult.ok then
		-- ⚠ `detail` 的字段名**两个来源不一致**（2026-10-08 实测踩坑，导致每帧 format 报错）：
		--   · 布局内核 bg_layout.checkRange → { iMax/iMin, limit }
		--   · bg_ops 的宽度预检          → { iMax, maxI } / { iMin, minI }
		--   ⇒ 两种都要认；且**绝不把可能为 nil 的值塞进 string.format**。
		local extra = ""
		local d = planResult.detail
		if type(d) == "table" then
			if d.iMax ~= nil then
				local lim = d.limit or d.maxI
				if lim ~= nil then
					extra = tr("ase_detail_max", d.iMax, lim)
				else
					extra = tr("ase_detail_beyond", d.iMax)
				end
			elseif d.iMin ~= nil then
				local lim = d.limit or d.minI
				if lim ~= nil then
					extra = tr("ase_detail_min", d.iMin, lim)
				else
					extra = tr("ase_detail_beyond", d.iMin)
				end
			end
		end
		return tr("ase_not_possible") .. M.reasonText(planResult.reason) .. extra
	end
	local r = planResult.report or {}
	local kindName = M.kindText(r.kind)
	local shift = tonumber(r.shift) or 0
	local s
	if r.action == "remove" then
		-- ★ rev 75：移除 —— 「移除该列，剩余列将平移 N 格」（N = 列宽：轨道/客运
		--   站台 1、货运站台 2；含空档隔开的模块也一并移除，提示里不赘述）。
		s = tr("ase_desc_remove")
		if shift ~= 0 then s = s .. tr("ase_desc_shift", math.abs(shift)) end
	elseif r.action == "replace" or r.action == "module" then
		-- 替换：宽度不变 ⇒ 只写前半句（用户指定）；变窄/变宽都写"平移 N 格"（N=|shift|，不写方向）
		-- ★ 单模块替换（rev 86）与整列替换共用这句话术（用户要求"其他与替换工具保持一致"）。
		s = tr("ase_desc_replace", kindName)
		if shift ~= 0 then s = s .. tr("ase_desc_shift", math.abs(shift)) end
	else
		-- 插入：恒右移；填进空列（shift=0）⇒ 写"（无移位）"
		s = tr("ase_desc_insert", kindName)
		if shift > 0 then
			s = s .. tr("ase_desc_shift", shift)
		else
			s = s .. tr("ase_desc_noshift")
		end
	end
	if (r.droppedBuildings or 0) > 0 then
		s = s .. tr("ase_desc_drop", r.droppedBuildings)
	end
	return s
end

return M
