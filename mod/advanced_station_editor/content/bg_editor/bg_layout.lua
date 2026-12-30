--[[----------------------------------------------------------------------------
bg_layout.lua —— 车站模块布局内核（纯 Lua，零引擎依赖，可离线单测）

职责：把「车站的 modules 表」读成坐标化的单元格，做插入/删除/替换的整列运算，
      再写回一张新的 modules 表。**不碰任何 api.*、不改动模块条目本身。**

为什么单独一层：
  · 插入 / 删除 / 替换在数据层是同一套「重编号」算子，写一次三处复用；
  · 不依赖引擎 ⇒ 可以用普通 Lua 解释器跑单测，先保证逻辑对，再上游戏验证。

原版槽位 id 编码（取自 base/content/stations/rail.zip!rail/modular_station/
modular_station.script.lua 的 GetId，逐字核对）：
  mainBuildingSlotId = 3400000
     headLeft   (0): 3400000 + 300000 + 1000*i + 20*j + o   = 3700000 + 1000i + 20j + o
     headRight  (1): 3400000 + 400000 + 1000*i + 20*j + o   = 3800000 + 1000i + 20j + o
     throughFront(2):3400000 + 200000 + 3000*i + 40*j + 10*k + o
     throughBack (3):3400000 +        0 + 3000*i + 40*j + 10*k + o
  trackTag   : 8400000  + 1000*i + 10*j
  platformTag: 6400000（货运 c=cargoTag）或 7400000（客运 passengerTag） + 1000*i + 10*j
  addonTag   : 10400000（雨棚 roofTag）或 10800000（地道口 genericAddonTag） + 1000*i + 10*j
  另有 platformSlotId = 4400000（原版定常量，运行时 GetId 未使用，这里按"通用站台"兼容）

★ 关键设计决策（V1）
  1) 站房族（id < 4,000,000）**不做位移、不重编码**，只做"保留 / 显式删除"。
     理由：站房四种子族的 id 空间互相重叠（step 3000 vs 1000、base 相差 10 万级），
     无法从 id 反推唯一子族；而原版站房的核心条目本来存在 i = 0（站房那一端），
     插入点 k >= 1 时它完全不受影响。所以：
        通过式车站 + 插入点 k >= 1  → 站房原样保留
        通过式车站 + 插入点 k <= 0  → 显式删除全部站房条目（避免失配残留）
        尽头式车站（head）           → 显式删除全部站房条目
  2) 一条「列」以 i（横向格，5 m/格）为单位。span = 该列占的格数：
        股道 1、客运站台 1、货运站台 2。插入/替换的位移量 = span。
  3) 只重排**键**，条目的值（table 或 string）原样搬运，绝不改写内容。

条目形态（★ 2026-10-07 从存档实测确认，务必遵守）：
  运行时 params.modules[id] == { name = "<resPath>", variant = <number> }
  · createTemplateFn 写入的是**纯字符串**，由**引擎规范化**成上面这张表；
  · 引擎 C++ 侧读 variant 用的是 lua::Table::Get —— **缺键直接抛异常并崩游戏**
    （不是返回 nil！），所以"自己写 modules 表"就必须自己补 variant。
  · 实测：原版车站 / 工业建筑的所有条目 variant 都是 0（默认变体）。
  本内核对外统一产出规范条目：见 makeEntry() / normalize()。
------------------------------------------------------------------------------]]

local M = {}

-- ===== 常量 ==================================================================

M.PLATFORM_WIDTH  = 5      -- 每个 i 格 5 m
M.PLATFORM_LENGTH = 40     -- 每个 j 格 40 m

-- 非站房族的基准 id（用"最近基准 + 余数"解码，见 decode()）
M.NON_BUILDING_BASES = {
	{ base = 4400000,  kind = "platform_generic" },
	{ base = 6400000,  kind = "platform_cargo"   },
	{ base = 7400000,  kind = "platform_pax"     },
	{ base = 8400000,  kind = "track"            },
	{ base = 9400000,  kind = "stairs"           },
	{ base = 10400000, kind = "roof"             },
	{ base = 10800000, kind = "addon"            },
}

-- 站房族上界：所有 id < 该值者一律视为站房（原版唯一低于 4000000 的基准是 3400000 族）
M.BUILDING_LIMIT = 4000000

-- 每种列占的格数（span）
M.SPAN = {
	track            = 1,
	platform_pax     = 1,
	platform_cargo   = 2,
	platform_generic = 1,
	stairs           = 1,
	roof             = 1,
	addon            = 1,
}

-- 参与位移/删除的族（站房由专门规则处理）
M.SHIFTABLE = {
	track = true, platform_pax = true, platform_cargo = true,
	platform_generic = true, stairs = true, roof = true, addon = true,
}

-- 解码时允许的误差（i 之外的部分：简单族 = 10*j ∈ ±100；站房族 = 40j+10k+o ∈ ±500）
local SIMPLE_TOLERANCE = 300
local NEAREST_BASE_WINDOW = 500000

-- ===== 条目形态（引擎契约） ==================================================

--- 新建条目的 variant 默认值。实测原版所有条目都是 0。
M.ENTRY_VARIANT_DEFAULT = 0

--- 取条目的模块资源名（兼容 { name = ... } 表形态与纯字符串形态）。
function M.entryName(entry)
	if type(entry) == "table" then return entry.name end
	if type(entry) == "string" then return entry end
	return nil
end

--- 造一个**符合引擎契约**的条目：{ name = path, variant = <继承或默认> }。
-- @param path 模块资源名（nil = 保留 src 的名字）
-- @param tpl  可选：function(path) -> 参考条目（用于继承 variant 等引擎字段）
-- @param src  可选：直接继承的条目（规范化已有条目时用）
function M.makeEntry(path, tpl, src)
	local ref = src
	if ref == nil and tpl ~= nil then ref = tpl(path) end

	local e = {}
	if type(ref) == "table" then
		for k, v in pairs(ref) do e[k] = v end      -- 原样继承引擎字段（variant 等）
	end
	if path ~= nil then e.name = path end
	if e.name == nil and type(ref) == "string" then e.name = ref end
	if e.variant == nil then e.variant = M.ENTRY_VARIANT_DEFAULT end
	return e
end

--- 从现有 modules 里收集"参考条目"，供新建列继承引擎字段。
-- 优先同名条目；找不到就退回任意一条现成条目（variant 实测恒为 0，兜底安全）。
function M.collectTemplates(modules)
	local byName, first = {}, nil
	for _, entry in pairs(modules or {}) do
		local n = M.entryName(entry)
		if type(n) == "string" and n ~= "" then
			if byName[n] == nil then byName[n] = entry end
			if first == nil then first = entry end
		end
	end
	return function(path)
		if path ~= nil and byName[path] ~= nil then return byName[path] end
		return first
	end
end

--- 规范化整张 modules 表：每个条目都变成 { name, variant } 形态的表。
--   ① 修掉"我们早期版本写出的、缺 variant 的坏条目"（那种条目会让模块建造器崩）；
--   ② 把引擎可能留下的纯字符串条目补全（幂等：对已规范的条目无副作用）。
function M.normalize(modules, tpl)
	if tpl == nil then tpl = M.collectTemplates(modules) end
	local out = {}
	for id, entry in pairs(modules or {}) do
		out[id] = M.makeEntry(M.entryName(entry), tpl, entry)
	end
	return out
end

--- 诊断：统计条目"键集合 → 数量"，用于日志确认引擎契约没变。
-- @return shapes = { ["name,variant"] = 12, ... }, total
function M.entryShapes(modules)
	local shapes, total = {}, 0
	for _, entry in pairs(modules or {}) do
		total = total + 1
		local keys = {}
		if type(entry) == "table" then
			for k in pairs(entry) do keys[#keys + 1] = tostring(k) end
			table.sort(keys)
		else
			keys[1] = "<" .. type(entry) .. ">"
		end
		local sig = table.concat(keys, ",")
		shapes[sig] = (shapes[sig] or 0) + 1
	end
	return shapes, total
end

-- ===== 解码 / 编码 ===========================================================

--- 解码一个 slotId。
-- @return table { kind=..., i=..., j=..., res=... } 或 nil（无法识别）
--   res = 该 id 相对 (base + 1000*i) 的余数。重编码时把它原样加回去，
--         从而保证"只改 i"这一件事，绝不丢 j / k / o 的信息。
function M.decode(id)
	if type(id) ~= "number" then return nil end

	if id < M.BUILDING_LIMIT then
		return { kind = "building", i = nil, j = nil, res = nil }
	end

	-- 找最近的基准（各基准相距 1,000,000，而 |id - base| 最多约 20 万 ⇒ 唯一）
	local best, bestDist = nil, math.huge
	for _, c in ipairs(M.NON_BUILDING_BASES) do
		local d = math.abs(id - c.base)
		if d < bestDist then best, bestDist = c, d end
	end
	if best == nil or bestDist > NEAREST_BASE_WINDOW then
		return { kind = "unknown", i = nil, j = nil, res = nil }
	end

	local d = id - best.base
	local i = math.floor(d / 1000 + 0.5)          -- 四舍五入到最近的 1000
	local res = d - 1000 * i
	if math.abs(res) > SIMPLE_TOLERANCE then
		return { kind = "unknown", i = nil, j = nil, res = nil }
	end
	local j = math.floor(res / 10 + 0.5)
	return { kind = best.kind, i = i, j = j, res = res, base = best.base }
end

--- 把解码结果按新的 i 重新编码（res 原样保留）。
function M.encode(decoded, newI)
	if decoded == nil then return nil end
	if decoded.kind == "building" or decoded.kind == "unknown" then return nil end
	return decoded.base + 1000 * newI + decoded.res
end

-- ===== 读入 ==================================================================

--- 把 modules 表读成单元格列表。
-- @param modules { [slotId] = entry }
-- @return cells, info
--   cells = { { id=, kind=, i=, j=, res=, entry= }, ... }（只含可解码者）
--   info  = { jMin, jMax, iMin, iMax, buildings = {id,...}, unknown = {id,...}, total = n }
function M.read(modules)
	local cells, buildings, unknown = {}, {}, {}
	local jMin, jMax, iMin, iMax = nil, nil, nil, nil
	local total = 0

	for id, entry in pairs(modules or {}) do
		total = total + 1
		local d = M.decode(id)
		if d == nil or d.kind == "unknown" then
			unknown[#unknown + 1] = id
		elseif d.kind == "building" then
			buildings[#buildings + 1] = id
		else
			cells[#cells + 1] = {
				id = id, kind = d.kind, i = d.i, j = d.j, res = d.res, base = d.base, entry = entry,
			}
			if iMin == nil or d.i < iMin then iMin = d.i end
			if iMax == nil or d.i > iMax then iMax = d.i end
			if jMin == nil or d.j < jMin then jMin = d.j end
			if jMax == nil or d.j > jMax then jMax = d.j end
		end
	end

	return cells, {
		jMin = jMin, jMax = jMax, iMin = iMin, iMax = iMax,
		buildings = buildings, unknown = unknown, total = total,
	}
end

--- 统计某一列（i 区间）里都有哪些族，用于判定"这一列的宽度/类型"。
function M.columnProfile(cells, fromI, toI)
	local kinds = {}
	local jSet = {}
	for _, c in ipairs(cells) do
		if c.i >= fromI and c.i <= toI then
			kinds[c.kind] = (kinds[c.kind] or 0) + 1
			jSet[c.j] = true
		end
	end
	local js = {}
	for j in pairs(jSet) do js[#js + 1] = j end
	table.sort(js)
	return kinds, js
end

--- 「长度建造模式二」的核心：算出**选中列自己的 j 范围**（**纯函数**，有离线单测）。
--
--   2026-10-13 用户需求（rev 71）：模式二下，插入/替换的新列「长度和位置」与
--   选中的列保持一致 —— 即新列的 j 范围 = 选中列（含跨格吸附）实际占用的 j 范围，
--   而不是整站最长的 j 范围（模式一，旧行为）。
--
--   @param cells  M.read() 产出的单元格列表
--   @param fromI  选中列起始 i（调用方先用 resolveColumn 吸附好，含货运站台跨格）
--   @param toI    选中列末尾 i
--   @return jFrom, jTo   选中列自己的 j 范围；该列**一格模块都没有**（空位）时
--                        返回 nil —— 调用方必须回落到整站 j 范围（空列无从"跟随"）。
function M.selectedJRange(cells, fromI, toI)
	local _, js = M.columnProfile(cells, fromI, toI)
	if js == nil or #js == 0 then return nil end
	return js[1], js[#js]
end

-- ===== 规划：插入 ============================================================

--- 在 atI 处插入一个 span 格宽的整列。
-- @param modules 现有 modules 表
-- @param atI     插入位置（i 坐标）。新列占据 [atI, atI+span-1]
-- @param spec    { kind = "track"|"platform_pax"|"platform_cargo", asset = "<resPath>",
--                  side = "right"|"left", head = true|false,
--                  jFrom = , jTo = (可选，缺省按长度建造模式取：模式一 = 整站 j 范围，
--                                  模式二 followSelected = 选中列自己的 j 范围) }
-- @return newModules, report
--   report = { ok, reason, shiftedCount, addedCount, droppedBuildings,
--              oldIRange = {min,max}, newIRange = {min,max}, added = {id,...} }
function M.planInsert(modules, atI, spec)
	local report = { ok = true, action = "insert", atI = atI, added = {}, droppedBuildings = 0 }

	local span = M.SPAN[spec.kind]
	if span == nil then
		return modules, { ok = false, reason = "unknown_kind:" .. tostring(spec.kind) }
	end

	-- 插入位置语义：
	--   side = "right"（默认）→ 新列插在"选中列的右侧"：选中列本身不动，其右侧整体右移
	--   side = "left"         → 新列插在"选中列的左侧"：选中列及其右侧整体右移
	--   ★ v0.23.0「空列吸收」（用户需求）：紧邻的空列**直接填**，不产生平移 ——
	--     1 格模块（轨道/客运站台）：相邻那一列整列空 ⇒ 直接填入（不移动任何列）；
	--     2 格模块（货运站台）：相邻两列都空 ⇒ 直接占两列；只有一列空 ⇒ 整体右移 1 格；
	--                            都不空 ⇒ 整体右移 2 格（原行为）。
	--   宽度上限天然跟着走：只有真产生位移时才可能越界（checkRange 读结果表）。
	-- ★ refI / refSpan 走 resolveColumn 吸附：点到货运站台的"第二格"时，
	--   会归位到该列起始格，并按整条列（2 格）决定左右边界 —— 否则新列会
	--   落在货运站台的第二格里 ⇒ 重叠 ⇒ 引擎 "Duplicate edges found" 闪退。
	local refI, refSpan = M.resolveColumn(modules, atI)
	local dir = (spec.side == "left") and -1 or 1
	local shiftFrom, insertAt, shiftSpan
	if dir > 0 then
		local base = refI + refSpan
		insertAt = base
		if span == 1 then
			shiftSpan = M.columnEmpty(modules, base) and 0 or 1
		else
			if M.columnEmpty(modules, base) and M.columnEmpty(modules, base + 1) then
				shiftSpan = 0
			elseif M.columnEmpty(modules, base) then
				shiftSpan = 1
			else
				shiftSpan = span
			end
		end
		shiftFrom = base
	else
		if span == 1 then
			if M.columnEmpty(modules, refI - 1) then
				shiftSpan, insertAt = 0, refI - 1
			else
				shiftSpan, insertAt = 1, refI
			end
		else
			if M.columnEmpty(modules, refI - 1) and M.columnEmpty(modules, refI - 2) then
				shiftSpan, insertAt = 0, refI - 2
			elseif M.columnEmpty(modules, refI - 1) then
				shiftSpan, insertAt = 1, refI - 1
			else
				shiftSpan, insertAt = span, refI
			end
		end
		shiftFrom = refI
	end
	report.absorbed = (shiftSpan == 0)

	local cells, info = M.read(modules)
	if #cells == 0 and #info.buildings == 0 then
		return modules, { ok = false, reason = "no_modules" }
	end

	-- j 范围（长度建造模式，rev 71；rev 72 升级为"精确 j 集合"）：
	--   模式一（缺省）= 整站 j 范围（info.jMin..jMax，= 车站最大长度，旧行为）；
	--   模式二（spec.followSelected）= **选中列**（refI..refI+refSpan-1，已按
	--     resolveColumn 吸附含货运站台跨格）**实际占用的 j 集合** —— rev 72 按
	--     用户需求从"连续区间"升级为"精确集合"：选中列中间有空洞时，新列在同样的
	--     j 位置也留空洞，这才是"位置、长度和选中列保持一致"的完整语义。
	--     选中列一格模块都没有（往空位里插）时无从"跟随" ⇒ 回落整站范围
	--     （绝不因为模式二而让插入失败）。
	--   显式 spec.jFrom / spec.jTo（既有调用）优先级仍最高 ⇒ 走连续区间路径。
	local jList = nil
	local jFrom = spec.jFrom or info.jMin
	local jTo   = spec.jTo   or info.jMax
	if spec.followSelected and spec.jFrom == nil and spec.jTo == nil then
		local selJs = select(2, M.columnProfile(cells, refI, refI + refSpan - 1))
		if selJs ~= nil and #selJs > 0 then
			jList = selJs
			jFrom = selJs[1]
			jTo   = selJs[#selJs]
		end
	end
	if jFrom == nil or jTo == nil then
		return modules, { ok = false, reason = "no_j_range" }
	end

	local out = {}
	local tpl = M.collectTemplates(modules)     -- 新列条目继承引擎字段（variant 等）

	-- 1) 位移：i >= shiftFrom 的格子整体 +shiftSpan（吸收空列时 shiftSpan = 0 ⇒ 不动）
	local shifted = 0
	for _, c in ipairs(cells) do
		local newI = (c.i >= shiftFrom) and (c.i + shiftSpan) or c.i
		if newI ~= c.i then shifted = shifted + 1 end
		local newId = M.encode(c, newI)
		if newId ~= nil then out[newId] = c.entry end
	end
	report.shiftedCount = shifted

	-- 2) 站房处理（见 M.mustDropBuildings 的说明：按站房**实际占用列**判定，
	--    主站房在插入点左侧、不会被顶到时一律保留）
	local dropBuildings = M.mustDropBuildings(spec, insertAt, shiftFrom)
	if not dropBuildings then
		for _, id in ipairs(info.buildings) do out[id] = modules[id] end
	else
		report.droppedBuildings = #info.buildings
	end
	for _, id in ipairs(info.unknown) do out[id] = modules[id] end   -- 不认识的条目原样保留

	-- 3) 新列（rev 72：模式二传精确 j 集合，支持选中列带空洞）
	local added = M.buildColumn(spec, insertAt, span, jFrom, jTo, tpl, jList)
	for id, entry in pairs(added) do out[id] = entry end
	report.addedCount = M.countTable(added)
	for id in pairs(added) do report.added[#report.added + 1] = id end
	table.sort(report.added)

	-- ★ 整表规范化：补齐 variant（引擎 C++ 缺键会直接崩），顺手治愈历史坏条目
	out = M.normalize(out, tpl)

	-- 4) 宽度上限（两级判据；软越界由适配层事后校验）
	local bad, notice = M.checkRange(out, spec)
	if bad ~= nil then
		bad.report = report
		return modules, bad
	end
	if notice ~= nil then report.softOvershoot = notice end

	report.ok = true
	return out, report
end

-- ===== 规划：替换 ============================================================

--- 判定 atI 这一列占几格（货运站台 2 格，其余 1 格；该列为空时按 1）。
function M.columnSpan(modules, atI)
	local cells = M.read(modules)
	local kinds = M.columnProfile(cells, atI, atI)
	if (kinds["platform_cargo"] or 0) > 0 then return 2 end
	return 1
end

--- ★ 把"玩家指向的 i"归位到它**所属的那一列**：返回 (起始 i, 该列宽度)。
--
-- 为什么必须做（2026-10-07 实测闪退）：
--   货运站台占 2 格，但**模块只写在起始 i**，i+1 是空的。
--   玩家点到 i+1 时，如果按"这是一个 1 格宽的空列"处理，就会在 i+1 插一个新列 ——
--   而它正好落在货运站台的第二格里 ⇒ 两个建筑重叠 ⇒ 引擎
--   `Assertion false && "Duplicate edges found"` 直接 Fatal error 闪退。
--   吸附回起始 i 之后，语义就变成"替换掉整条货运站台"，与玩家直觉一致。
--
-- 判据（原版 modular_station.script.lua 的 GetModuleAt 用法印证）：
--   GetModuleAt(i) 会把 cargo[i-1] 也算作 i 处的模块 ⇒ 货运站台确实占 i..i+1。
function M.resolveColumn(modules, atI)
	local cells = M.read(modules)

	local kinds = M.columnProfile(cells, atI, atI)
	if (kinds["platform_cargo"] or 0) > 0 then
		return atI, 2                                  -- 指在货运站台起始格
	end

	for _, c in ipairs(cells) do
		if c.i == atI then return atI, 1 end           -- 该 i 上有模块 ⇒ 单格列
	end

	-- atI 是空的：看它是不是紧跟在某个多格列之后的"后半格"
	local prev = M.columnProfile(cells, atI - 1, atI - 1)
	if (prev["platform_cargo"] or 0) > 0 then
		return atI - 1, 2                              -- 吸附回货运站台起始格
	end

	return atI, 1                                      -- 真的是一列空位
end

--- 第 i 列是否"整列皆空"。★ 必须考虑多格列的**隐含占位**：
--   i-1 处若有 2 格列（货运站台），它的第二格就压在 i 上 ⇒ i 不算空
--  （否则会被当成空列去填 ⇒ 与货运站台第二格重叠 ⇒ 引擎闪退）。
function M.columnEmpty(modules, i)
	for _, c in ipairs(M.read(modules)) do
		local sp = M.SPAN[c.kind] or 1
		if c.i <= i and (c.i + sp - 1) >= i then return false end
	end
	return true
end

--- 某一格 (i, j) 上是不是**轨道模块**（含多格列的隐含占位判据，与 cellEmpty 同源）。
--   用途：轨道连通性检查 —— 见 planReplaceModule 里的"孤立轨道段"安全网。
function M.trackAt(modules, i, j)
	for _, c in ipairs(M.read(modules)) do
		if c.j == j and c.kind == "track" then
			local sp = M.SPAN[c.kind] or 1
			if c.i <= i and (c.i + sp - 1) >= i then return true end
		end
	end
	return false
end

--- ★★ rev 89：**全站/单列"孤立轨道段"体检** —— 一次遍历，O(n) ★★
--
-- 【为什么需要它】rev 87 发现"同列 j±1 都不是轨道的孤立轨道段"会让引擎在重建路网时
--   生成与既有边重合的连接边（`construction_util_connector.cpp:222 Duplicate edge`
--   ⇒ `TransportNetworkSystem.cpp:308` fatal assert ⇒ 闪退，引擎**不会**回 `success=false`）。
--   rev 87 的应对是"**发现就拦**"，但那个判据只看了"新写入的那一格"；
--   还有两条**同样会产出孤立段**的路径它拦不到：
--     ① 长度模式二（跟随选中）会让新列**中间留空洞** ⇒ 空洞两侧的单格轨道段都孤立；
--     ② 存档里已经存在的孤立段（旧版本写下的）不会被复查。
--   ⇒ 现在统一成"**看结果**"：对规划出来的 modules 表做一次体检，任何一个轨道格
--     上下列都不是轨道就算孤立段。判据与 rev 87 完全同源（`makeTrack` 的 `snapNodes`
--     就是按 (i, j±1) 是不是轨道决定的），只是从"只看一格"升级成"看全部"。
--
-- @param modules 规划产出的 modules 表
-- @param onlyI 可选：只检查这一列（i 相等）—— 用于"只对本次改动的列负责"的场合
-- @return 描述串（如 `i=3,j=-1`）或 nil（没有孤立段）
function M.findLoneTrack(modules, onlyI)
	local cells = M.read(modules)
	-- 先建 (i, j) → kind 的索引：逐格扫会退化成 O(n²)（悬浮每帧都会调到）
	local track = {}
	for _, c in ipairs(cells) do
		if c.kind == "track" then track[c.i .. "," .. c.j] = true end
	end
	for _, c in ipairs(cells) do
		if c.kind == "track" and (onlyI == nil or c.i == onlyI) then
			if not track[c.i .. "," .. (c.j - 1)] and not track[c.i .. "," .. (c.j + 1)] then
				return string.format("i=%s,j=%s", tostring(c.i), tostring(c.j))
			end
		end
	end
	return nil
end

--- ★★ rev 89 定案（用户 2026-10-15 拍板方案 B）：孤立轨道段 = **一律拦下** ★★
--
--   依据（放行版实测，stdout.txt 11:37–11:38）：货运 (16,0) 被孤立段预警命中却侥幸没崩
--   （旁边无贴身轨道边），客运 (9,-1) 被预警命中后**当场 Duplicate edges 闪退**
--   （紧邻 i=8 既有轨道行）⇒ 崩不崩取决于周边布局，不可赌 ⇒ 检测到就不放行。
--   拦下文案（用户指定）：`ase_r_lone_track` = "该行为可能导致游戏闪退，请手动替换"。
--   覆盖两条路径：
--     · 单模块替换（planReplaceModule）：新写入的那格会孤立 ⇒ 拦（见函数内安全网）；
--     · 整列插入 / 替换（planInsert / planReplace）：长度模式二（followSelected）按选中列
--       的 j 集合留空洞，空洞两侧的轨道段可能孤立 ⇒ 结果体检 `findLoneTrack` ⇒ 拦。

--- 实际占用范围（把多格列的 span 算进去）：返回 lo, hi。
function M.occupiedRange(modules)	local cells = M.read(modules)
	local lo, hi = nil, nil
	for _, c in ipairs(cells) do
		local span = M.SPAN[c.kind] or 1
		local a, b = c.i, c.i + span - 1
		if lo == nil or a < lo then lo = a end
		if hi == nil or b > hi then hi = b end
	end
	return lo, hi
end

--- ★ 重叠体检：多格列（货运站台）的第二格里不该有任何模块。
--   返回 problems 列表；空表 = 布局合法。这是"Duplicate edges 闪退"的安全网。
function M.findOverlap(modules)
	local cells, info = M.read(modules)
	local byI = {}
	for _, c in ipairs(cells) do
		byI[c.i] = byI[c.i] or {}
		byI[c.i][c.kind] = (byI[c.i][c.kind] or 0) + 1
	end
	local problems = {}
	local reported = {}
	for _, c in ipairs(cells) do
		if c.kind == "platform_cargo" and not reported[c.i] then
			reported[c.i] = true
			local nxt = byI[c.i + 1]
			if nxt ~= nil then
				local names = {}
				for k in pairs(nxt) do names[#names + 1] = k end
				table.sort(names)
				problems[#problems + 1] = string.format(
					"货运站台 @i=%d 占 %d..%d，但 i=%d 上还有 %s ⇒ 会重叠",
					c.i, c.i, c.i + 1, c.i + 1, table.concat(names, ","))
			end
		end
	end
	return problems, info
end

--- 宽度上限校验（**两级**判据）。
--
-- ★ 为什么必须两级（2026-10-07 实测教训）：
--   车站的可用范围 = 引擎给它建的**槽位范围**。但槽位是"某格有模块、或相邻格有模块"
--   才生成的，所以    槽位末端 = min(硬上限, 占用末端 + 1)。
--   由此得到两条不同强度的结论：
--     · 槽位末端 ≤ 占用末端 ⇒ 只能是 min(…) 取了占用末端 ⇒ 硬上限 ≤ 占用末端
--                             ⇒ **确证已到硬上限**，任何加宽都会被静默丢列 ⇒ 拦下
--     · 槽位末端 >  占用末端 ⇒ 只能推出 硬上限 ≥ 槽位末端，**推不出确切上限**
--                             ⇒ 放行，但打 `softOvershoot` 记号；
--                               适配层会在重建后**事后校验**（真丢列就回滚，
--                               并把观测到的槽位末端记为这个车站的**确切硬上限**，以后精确预判）
--   （早期版本只有一条"结果越界就拦下"的判据，会把"车站还很窄、只是要变宽 2 格"
--    误判成超限 —— 实测症状：插入货运站台时**所有列**都提示宽度上限。）
--
-- 若调用方已知确切硬上限（spec.hardIMin/hardIMax，来自事后校验的学习结果），
-- 那就用精确判据，不再走两级。
--
-- @param spec 需要 curMin/curMax（当前占用范围）、slotIMin/slotIMax（槽位范围）、
--             可选 hardIMin/hardIMax（确切硬上限）
-- @return refusal, notice
--   refusal = { ok=false, reason="over_width_limit", detail={...} } 或 nil
--   notice  = { side="right"|"left", iMax/iMin, limit } 或 nil（软越界，需事后校验）
function M.checkRange(modules, spec)
	if spec == nil then return nil end
	local lo, hi = M.occupiedRange(modules)
	if hi == nil and lo == nil then return nil end

	local function refuse(detail)
		return { ok = false, reason = "over_width_limit", detail = detail }
	end

	-- 右边界
	if hi ~= nil then
		if spec.hardIMax ~= nil then
			if hi > spec.hardIMax then
				return refuse({ iMax = hi, limit = spec.hardIMax, exact = true })
			end
		elseif spec.slotIMax ~= nil and hi > spec.slotIMax then
			if spec.curMax ~= nil and spec.slotIMax <= spec.curMax then
				return refuse({ iMax = hi, limit = spec.slotIMax })          -- 确证已到上限
			end
			return nil, { side = "right", iMax = hi, limit = spec.slotIMax } -- 软越界 → 事后校验
		end
	end

	-- 左边界（对称）
	if lo ~= nil then
		if spec.hardIMin ~= nil then
			if lo < spec.hardIMin then
				return refuse({ iMin = lo, limit = spec.hardIMin, exact = true })
			end
		elseif spec.slotIMin ~= nil and lo < spec.slotIMin then
			if spec.curMin ~= nil and spec.slotIMin >= spec.curMin then
				return refuse({ iMin = lo, limit = spec.slotIMin })
			end
			return nil, { side = "left", iMin = lo, limit = spec.slotIMin }
		end
	end

	return nil
end

--- 这次操作是否**必须**删除站房条目？（v0.31.1，用户实测修正）
--
-- 以前是 `head or (insertAt <= 0)` —— 太粗。反例（用户实测）：
--   主站房在左侧（占 i<=-1），在 i=-1 处**向右**插入 ⇒ 新列落在 i=0，
--   站房完全不会被顶到，却因为 `insertAt <= 0` 被误判成"要拆除"。
--
-- 现在优先用**站房实际占用列**（spec.buildingCols，适配层从槽位变换算出）：
--   设 threshold = min(insertAt, shiftFrom)（新列起点，或右移区域的起点，取更靠左者）；
--   只要有站房列 c >= threshold ⇒ 站房落在"新列本身 / 会被右移的区域"里 ⇒ 必然失配 ⇒ 删全部站房。
--   全部站房列都 < threshold ⇒ 站房在插入点左侧、不受影响 ⇒ 原样保留。
--
-- 兜底：拿不到 buildingCols（空表）时退回旧启发式，保证行为不退化。
-- 尽头式车站（head）仍一律删除：主站房在站台中部、其 id 里带 i，而站房族不做重编码。
function M.mustDropBuildings(spec, insertAt, shiftFrom)
	if spec == nil then return false end
	if spec.head then return true end
	local bc = spec.buildingCols
	if type(bc) == "table" and #bc > 0 then
		local a = insertAt or 0
		local b = shiftFrom or a
		local threshold = (a < b) and a or b
		for _, c in ipairs(bc) do
			if c >= threshold then return true end
		end
		return false
	end
	return (insertAt or 0) <= 0      -- 旧启发式
end

--- 把 atI 处的**那一整列**原地替换成 spec 指定的列（宽度差由右侧整体平移补偿）。
--
-- ★ 替换**没有"左/右"概念**（2026-10-07 按用户反馈修正）：
--   选中的那一列被换掉，新列**左端对齐原列左端**（i = atI），右侧一切按
--   (新宽度 - 原宽度) 平移：
--       原 2 格 → 新 1 格：右侧整体左移 1（左补齐）
--       原 1 格 → 新 2 格：右侧整体右移 1
--   `spec.side` 对替换**被忽略** —— 旧实现复用 planInsert 的左右语义，
--   导致在 UI 里选了"右侧"就会插到隔壁列去（用户实测的症状）。
--
-- 实现 = 「删掉 [atI, atI+oldSpan-1]」+「在 atI 插入新列」，一次遍历完成。
function M.planReplace(modules, atI, spec)
	local newSpan = M.SPAN[spec.kind]
	if newSpan == nil then
		return modules, { ok = false, reason = "unknown_kind:" .. tostring(spec.kind) }
	end

	local cells, info = M.read(modules)
	-- ★ 吸附：点到货运站台的第二格时，归位到它的起始格并按整条列（2 格）处理
	local startI, oldSpan = M.resolveColumn(modules, atI)
	local hi = startI + oldSpan - 1
	local delta = newSpan - oldSpan

	-- ★ v0.23.0 空列吸收（用户需求）：变宽时若右侧需要的额外格子**整列皆空**，
	--   直接占用它们 —— 再右侧的列不需要平移（宽度自然也不用报越界）。
	--   例：[客运][轨道1][空][轨道2] 把轨道1 替换成货运站台 ⇒ [客运][轨道1][货运(2格)][轨道2]
	local absorbed = false
	if delta > 0 then
		local allEmpty = true
		for k = 1, delta do
			if not M.columnEmpty(modules, hi + k) then allEmpty = false break end
		end
		if allEmpty then delta = 0 absorbed = true end
	end

	-- ★ j 范围（长度建造模式，rev 71；rev 72 升级为"精确 j 集合"）：
	--   模式一（缺省）= 铺满整个车站的 j 范围（= 最长的那一列）。
	--     2026-10-07 按用户实测要求改：以前用"被替换列自己的 j 范围"，结果换出来的列
	--     可能比邻列短、留出空洞；现在统一填满到最长列，和插入行为一致。
	--   模式二（spec.followSelected，2026-10-13 用户需求）= **被替换列自己实际占用的
	--     j 集合**（rev 72：中间有空洞时新列同样留空洞 —— "位置、长度和选中列
	--     保持一致"的完整语义）。这等于把 2026-10-07 之前的旧行为做成一个可选模式。
	--     被替换列一格模块都没有时回落整站范围（理论上替换总指向已有列，仅作保险）。
	--   显式 spec.jFrom / spec.jTo（既有调用）优先级仍最高 ⇒ 走连续区间路径。
	local jList = nil
	local _, oldJs = M.columnProfile(cells, startI, hi)
	local jFrom = spec.jFrom or info.jMin or oldJs[1]
	local jTo   = spec.jTo   or info.jMax or oldJs[#oldJs]
	if spec.followSelected and spec.jFrom == nil and spec.jTo == nil
		and oldJs ~= nil and #oldJs > 0 then
		jList = oldJs
		jFrom = oldJs[1]
		jTo   = oldJs[#oldJs]
	end
	if jFrom == nil or jTo == nil then
		return modules, { ok = false, reason = "no_j_range" }
	end

	local out = {}
	local tpl = M.collectTemplates(modules)
	local removed, shifted = 0, 0

	for _, c in ipairs(cells) do
		if c.i >= startI and c.i <= hi then
			removed = removed + 1                       -- 被换掉的那一列
		else
			if c.i > hi then
				if delta ~= 0 then shifted = shifted + 1 end
				local nid = M.encode(c, c.i + delta)
				if nid ~= nil then out[nid] = c.entry end
			else
				local nid = M.encode(c, c.i)
				if nid ~= nil then out[nid] = c.entry end
			end
		end
	end

	-- 站房规则与插入一致（尽头式，或站房列落在被替换/右移的区域内时才删除）
	local dropped = 0
	if M.mustDropBuildings(spec, startI, startI) then
		dropped = #info.buildings
	else
		for _, id in ipairs(info.buildings) do out[id] = modules[id] end
	end
	for _, id in ipairs(info.unknown) do out[id] = modules[id] end

	local added = M.buildColumn(spec, startI, newSpan, jFrom, jTo, tpl, jList)
	for id, entry in pairs(added) do out[id] = entry end

	out = M.normalize(out, tpl)

	-- 宽度上限（同插入：两级判据 + 软越界记号）
	local bad, notice = M.checkRange(out, spec)
	if bad ~= nil then
		bad.report = { ok = true, action = "replace", atI = startI,
			oldSpan = oldSpan, newSpan = newSpan }
		return modules, bad
	end

	local report = {
		ok = true, action = "replace", atI = startI, requestedI = atI,
		oldSpan = oldSpan, newSpan = newSpan,
		removedCount = removed, shiftedCount = shifted,
		addedCount = M.countTable(added), droppedBuildings = dropped,
		absorbed = absorbed,
	}
	if notice ~= nil then report.softOvershoot = notice end
	return out, report
end

--- 删除 atI 起 spanOld 格宽的整列，其右侧整体左移补齐。
--   spanOld 省略 / 偏小时按 resolveColumn 吸附（点到货运站台第二格也能正确删整条）。
function M.planRemoveColumn(modules, atI, spanOld)
	local cells, info = M.read(modules)
	local startI, autoSpan = M.resolveColumn(modules, atI)
	local span = spanOld or autoSpan
	if span < autoSpan then span = autoSpan end

	local out = {}
	local removed, shifted = 0, 0
	local hi = startI + span - 1

	for _, c in ipairs(cells) do
		if c.i >= startI and c.i <= hi then
			removed = removed + 1                       -- 丢弃
		else
			local newI = (c.i > hi) and (c.i - span) or c.i
			if newI ~= c.i then shifted = shifted + 1 end
			local newId = M.encode(c, newI)
			if newId ~= nil then out[newId] = c.entry end
		end
	end
	for _, id in ipairs(info.buildings) do out[id] = modules[id] end
	for _, id in ipairs(info.unknown) do out[id] = modules[id] end

	-- 同样规范化（枚举内部的 remove 路径也可能被单独调用）
	-- ★ rev 75：report 补 `span`（实际删除的列宽）—— ops 层的 describe /
	--   wholeShift 要用它写"剩余列将平移 N 格"（货运站台 ⇒ 2）。
	return M.normalize(out), { ok = true, action = "remove",
		atI = startI, span = span, removedCount = removed, shiftedCount = shifted }
end

-- ===== 规划：单模块替换（2026-10-15 用户需求） ================================

--- 找出 (atI, atJ) 那一格的模块条目（返回 cell 记录或 nil）。
function M.findCell(cells, atI, atJ)
	for _, c in ipairs(cells) do
		if c.i == atI and c.j == atJ then return c end
	end
	return nil
end

--- 某一格 (i, j) 是否已被模块占用？
-- ★ 必须算**多格列的隐含占位**：货运站台（span 2）的模块只写在起始格 i，
--   但它压住 i 与 i+1 两格 ⇒ 只看"有没有 id 落在 i+1"会漏判（用户特别强调过）。
function M.cellEmpty(modules, i, j)
	for _, c in ipairs(M.read(modules)) do
		if c.j == j then
			local sp = M.SPAN[c.kind] or 1
			if c.i <= i and (c.i + sp - 1) >= i then return false end
		end
	end
	return true
end

--- 各族新条目用的 id 基准（与 NON_BUILDING_BASES 一致，这里只列**可替换**的三族）
M.NEW_BASE = {
	track          = 8400000,
	platform_pax   = 7400000,
	platform_cargo = 6400000,
}

--- 客运站台的附属槽基准（雨棚 / 地道口，写在同一格上）
M.ROOF_BASE  = 10400000
M.ADDON_BASE = 10800000

--- ★★ 单模块替换：只把 (atI, atJ) 这**一格**的模块换成 spec.kind / spec.asset ★★
--
-- 与 planReplace（整列替换）的根本区别：只动一个格子，其它行一个模块都不碰。
--
-- 格数变化时的平移（逐条照抄用户给的三条规则）：
--   1→2 且 (atI+1, atJ) 有模块 ⇒ 第 atI+1 列及其右侧整体**右移 1 格**；
--   1→2 且 (atI+1, atJ) 空     ⇒ 直接占住那一格，**不平移**（report.absorbed = true）；
--   2→1 且替换后第 atI+1 列**整列皆空** ⇒ 第 atI+2 列及其右侧整体**左移 1 格**；
--   2→1 且第 atI+1 列不全空   ⇒ 正常替换，不平移；
--   1→1                        ⇒ 正常替换，不平移。
-- 货运站台特例：它占 2 格、模块写在起始格 ⇒ 判"列是否为空"必须用 M.columnEmpty
--   （含隐含占位判据），否则会把"货运站台的第二格"误当成空列去填 ⇒ 重叠闪退。
--
-- ★ 孤立轨道段（rev 87 发现 · rev 89 定案 = 用户拍板方案 B：**拦下**，见函数内安全网）：
--   把**非轨道**格换成**轨道**时，该格在 j 方向（同列上下）至少要有一个邻格也是轨道；
--   否则它是个"孤立段"—— 理由：轨道模块会生成路网边，同列上下都不接轨道的段
--   两端都是自由端点，引擎重建路网时会为它生成与既有边重合的连接边 ⇒
--   `Assertion 'false && "Duplicate edges found"'` **崩游戏**（引擎不会回 success=false）。
--   2026-10-15 实测：放行版真闪退（客运格紧邻既有轨道行 ⇒ 自由端吸附重合；
--   货运格只是侥幸）⇒ 崩不崩取决于周边布局，不可赌 ⇒ 检测到即拦（用户指定文案）。
--
-- @param spec { kind, asset, roof?, addon?, slotIMin/slotIMax/curMin/curMax/hardIMax… }
-- @return newModules, report（形状与 planInsert / planReplace 一致，便于复用上层通道）
function M.planReplaceModule(modules, atI, atJ, spec)
	if spec == nil then return modules, { ok = false, reason = "no_params" } end
	local newSpan = M.SPAN[spec.kind]
	local newBase = M.NEW_BASE[spec.kind]
	if newSpan == nil or newBase == nil then
		return modules, { ok = false, reason = "unknown_kind:" .. tostring(spec.kind) }
	end
	if atI == nil or atJ == nil then
		return modules, { ok = false, reason = "no_module_here" }
	end
	if type(spec.asset) ~= "string" or spec.asset == "" then
		return modules, { ok = false, reason = "no_asset" }
	end

	local cells, info = M.read(modules)
	local target = M.findCell(cells, atI, atJ)
	if target == nil then
		return modules, { ok = false, reason = "no_module_here" }
	end
	local targetSpan = M.SPAN[target.kind] or 1

	-- 1) 摘掉旧条目（其余条目原样搬运）
	local out = {}
	for _, c in ipairs(cells) do
		if c ~= target then
			local id = M.encode(c, c.i)
			if id ~= nil then out[id] = c.entry end
		end
	end
	for _, id in ipairs(info.buildings) do out[id] = modules[id] end
	for _, id in ipairs(info.unknown) do out[id] = modules[id] end

	-- 旧模块的附属条目：客运站台的雨棚 / 地道口写在**同一格**上，主模块一走它们
	-- 就成了孤儿（引擎那边对应的槽位也不再存在）⇒ 一并摘掉，避免残留坏条目。
	local auxDropped = 0
	if target.kind == "platform_pax" then
		for _, auxBase in ipairs({ M.ROOF_BASE, M.ADDON_BASE }) do
			local k = auxBase + 1000 * atI + 10 * atJ
			if out[k] ~= nil then out[k] = nil; auxDropped = auxDropped + 1 end
		end
	end

	-- 2) 平移（规则见函数头注释）
	local shiftFrom, shiftSpan, absorbed = nil, 0, false
	if newSpan > targetSpan then
		if M.cellEmpty(out, atI + 1, atJ) then
			absorbed = true                       -- (atI+1, atJ) 本来就空 ⇒ 直接占用
		else
			shiftFrom, shiftSpan = atI + 1, 1
		end
	elseif newSpan < targetSpan then
		if M.columnEmpty(out, atI + 1) then
			shiftFrom, shiftSpan = atI + 2, -1
		end
	end

	local shifted = 0
	if shiftSpan ~= 0 then
		local moved = {}
		for id, entry in pairs(out) do
			local d = M.decode(id)
			local nid = id
			if d ~= nil and d.i ~= nil and d.i >= shiftFrom then
				local e2 = M.encode(d, d.i + shiftSpan)
				if e2 ~= nil then nid, shifted = e2, shifted + 1 end
			end
			if moved[nid] ~= nil then
				return modules, { ok = false, reason = "overlap" }   -- 绝不覆盖既有条目
			end
			moved[nid] = entry
		end
		out = moved
	end

	-- 3) 放新模块（只放这一格；客运站台顺带把雨棚 / 地道口补上）
	local tpl = M.collectTemplates(modules)
	local added = {}
	local function put(base, name)
		if type(name) ~= "string" or name == "" then return end
		added[base + 1000 * atI + 10 * atJ] = M.makeEntry(name, tpl)
	end
	put(newBase, spec.asset)
	if spec.kind == "platform_pax" then
		put(M.ROOF_BASE, spec.roof)
		put(M.ADDON_BASE, spec.addon)
	end
	for id, e in pairs(added) do out[id] = e end

	out = M.normalize(out, tpl)

	-- ★★ 安全网（rev 87）：孤立轨道段 = 引擎闪退（2026-10-15 用户实测）★★
	--
	--   现场：用轨道替换站台（i=0 j=-1）⇒
	--     `construction_util_connector.cpp(222) Duplicate edge detected`
	--     ⇒ `TransportNetworkSystem.cpp:308 Assertion 'false && "Duplicate edges found"'` 闪退。
	--   机制（读 `_station/trainstationutil.lua:34-87` makeTrack 与其 snapshot 判定 :80-87）：
	--     每放一个轨道模块，引擎为它生成 12 条轨道边，并**按相邻格（同列 j±1）是不是轨道**
	--     决定这一段的两端是不是"自由端点（snapNode）"。自由端点会被引擎拿去自动吸附到
	--     附近路网 —— 而**同列上下都不接轨道的孤立段**两端都自由，吸附回路会生成与既有边
	--     重合的连接边 ⇒ Duplicate。
	--     这正好解释实测的两个对照：
	--       · i=3 j=0（轨道 → 轨道，同列上下都是轨道）⇒ 两端都"接上了"⇒ 不崩 ✓
	--       · i=0 j=-1（站台 → 轨道，同列 j=0 还是站台）⇒ 孤立段 ⇒ 崩 ✗
	--   ⇒ ★★ rev 89 定案（用户 2026-10-15 拍板方案 B）：**拦下** ★★
	--     2026-10-15 实测：放行版真闪退 —— 被预警命中的客运格 (9,-1) 紧邻 i=8 既有轨道行，
	--     孤轨自由端被引擎自动吸附、生成的连接边与既有边重合 ⇒ Duplicate edges found；
	--     同样被预警命中的货运格 (16,0) 只是侥幸没崩（旁边无贴身轨道边）。
	--     ⇒ 崩不崩取决于周边布局，不可赌 ⇒ 检测到孤立段就不放行（文案 = 用户指定）。
	--   ⚠ 只在"非轨道 → 轨道"时检查：反方向（轨道 → 站台）是"消除"轨道段，不会新造自由端。
	if spec.kind == "track" and target.kind ~= "track" then
		if not (M.trackAt(out, atI, atJ - 1) or M.trackAt(out, atI, atJ + 1)) then
			return modules, { ok = false, reason = "lone_track", action = "module",
				atI = atI, atJ = atJ,
				detail = { lone = string.format("i=%s,j=%s", tostring(atI), tostring(atJ)) } }
		end
	end

	-- 4) 宽度上限（同插入：两级判据 + 软越界记号）
	local bad, notice = M.checkRange(out, spec)
	if bad ~= nil then
		bad.report = { ok = true, action = "module", atI = atI, atJ = atJ,
			oldSpan = targetSpan, newSpan = newSpan, shift = shiftSpan }
		return modules, bad
	end

	local report = {
		ok = true, action = "module", atI = atI, atJ = atJ,
		oldKind = target.kind, kind = spec.kind,
		oldSpan = targetSpan, newSpan = newSpan,
		shift = shiftSpan, shiftedCount = shifted, absorbed = absorbed,
		removedCount = 1, removedAux = auxDropped,
		addedCount = M.countTable(added),
	}
	if notice ~= nil then report.softOvershoot = notice end
	return out, report
end

-- ===== 雨棚 / 地道口 放置位置（rev 96，用户需求） ============================

--- 站台列该放雨棚的 j。
--   ★ rev 97（用户 2026-11-07）：**≤ 160 m（≤4 格，40 m/格）整列全放**，含头尾。
--     与用户需求 5「去掉头尾」不矛盾：那条针对长站台；短站台按原版模板
--     （`modular_station.script.lua:184` 的 `or e - s <= 3`）全放 ——
--     否则 80 m 站台永远没有雨棚。
--   > 4 格：去掉头尾两格（用户需求 5）。
function M.roofPositionsFromList(list)
	local out = {}
	if #list <= 4 then
		for k = 1, #list do out[#out + 1] = list[k] end
		return out
	end
	for k = 2, #list - 1 do out[#out + 1] = list[k] end
	return out
end

--- 连续区间版本（无空洞列 / 单测用），规则与 roofPositionsFromList 一致。
function M.roofPositions(jMin, jMax)
	if type(jMin) ~= "number" or type(jMax) ~= "number" or jMax < jMin then return {} end
	local out = {}
	if (jMax - jMin + 1) <= 4 then
		for j = jMin, jMax do out[#out + 1] = j end
		return out
	end
	for j = jMin + 1, jMax - 1 do out[#out + 1] = j end
	return out
end

--- 已放置的位置里，有没有"离 j 不足 dist 格"的？
local function nearAny(j, seen, dist)
	for k in pairs(seen) do
		if math.abs(k - j) < dist then return true end
	end
	return false
end

--- 地道口（passenger_platform_addon）的位置。
--
--   ★ ≤ 320 m（≤ 8 格）：**逐字照抄原版车站模板**
--     （`modular_station.script.lua:167-199` 的 AddPassenger 里 addon 那一段）。
--     原版按 `s = -floor(len/2)` / `e = ceil(len/2)` 对称生成，这里把 s/e 换成
--     实际的 jMin/jMax（同一套公式，只是允许不对称的列）：
--       非尽头式：`j == center`；dist > 3 时再加 `j == s+1` 与 `j == e-1`
--       尽头式  ：`j == center` 或 `j == s`；dist > 3 时再加 `j == e-1`
--     ⇒ 2/3/4 格各 1 个，6/8 格各 3 个（与游戏里原版车站的观感一致）。
--
--   ★ > 320 m：用户规则（2026-11-06，2026-11-07 修订）——
--       ① jMin+1 与 jMax-1 各一个；② j = 0 一个；
--       ③ 从两端向中间**每间隔两格站台**放一个（步长 3），且相邻地道口之间
--          **至少隔 1 格站台**（|Δj| ≥ 2；rev 97 由「≥2 格」放宽至此）。
--          推进中一旦与已放置的位置挨得太近就**停止该方向** —— 继续推进只会更近。
--          （用户举的例子：j=4 之后的下一个候选是 j=1，它与 j=0 只隔 0 格 ⇒ 不放。）
--
-- @param head 尽头式车站（原版对 head 用的是另一套位置）
function M.underpassPositions(jMin, jMax, head)
	if type(jMin) ~= "number" or type(jMax) ~= "number" or jMax < jMin then return {} end
	local out, seen = {}, {}
	local function put(j)
		if j >= jMin and j <= jMax and not seen[j] then
			seen[j] = true
			out[#out + 1] = j
		end
	end

	local n = jMax - jMin + 1
	if n <= 8 then
		local s, e = jMin, jMax
		local center = math.floor((e - s) / 2) + s
		put(center)
		if head then
			put(s)
		elseif (e - s) > 3 then
			put(s + 1)
		end
		if (e - s) > 3 then put(e - 1) end
	else
		put(0)
		put(jMin + 1)
		put(jMax - 1)
		local j = jMax - 1 - 3
		while j > 0 do
			if nearAny(j, seen, 2) then break end
			put(j)
			j = j - 3
		end
		j = jMin + 1 + 3
		while j < 0 do
			if nearAny(j, seen, 2) then break end
			put(j)
			j = j + 3
		end
	end

	table.sort(out)
	return out
end

--- 把"候选 j"过滤成"只保留 list 里真有的 j"的集合。
--   ★ 为什么必须过滤：模式二（跟随选中列）时新列可能带空洞 —— 雨棚/地道口落到空洞上
--     就是往一个**没有站台槽位**的 id 写值（槽位是站台存在时才建的）⇒ 引擎无处安放。
function M.positionSet(cands, list)
	local have = {}
	for _, j in ipairs(list or {}) do have[j] = true end
	local set = {}
	for _, j in ipairs(cands or {}) do
		if have[j] then set[j] = true end
	end
	return set
end

-- ===== 生成新列 ==============================================================

--- 生成一整列的模块条目（按列类型决定要不要带雨棚/地道口/附属）。
-- @param tpl 可选：function(path) -> 参考条目，用于继承引擎字段（variant 等）
-- @param jList 可选（rev 72）：**精确的 j 集合**（升序数组）。给了就按它逐格放置
--   （支持中间有空洞的列 —— 模式二"位置和选中列完全一致"）；
--   没给则按连续区间 [jFrom, jTo] 放置（模式一 / 旧行为）。
-- 返回 { [slotId] = entry }，entry 形态与引擎契约一致：{ name = "<resPath>", variant = n }
function M.buildColumn(spec, atI, span, jFrom, jTo, tpl, jList)
	local out = {}
	local function put(base, i, j, path)
		if path == nil then return end
		out[base + 1000 * i + 10 * j] = M.makeEntry(path, tpl)
	end

	-- ★ 遍历器：jList 优先 —— 精确集合（允许空洞）；否则连续区间。
	--   jList 为 nil / 空表 / 不是数组时一律回落区间路径，绝不静默生成空列。
	--   rev 96：先**物化**成 list —— 雨棚/地道口要读首尾格来算位置。
	local list = {}
	if type(jList) == "table" and #jList > 0 then
		for _, j in ipairs(jList) do list[#list + 1] = j end
	else
		for j = jFrom, jTo do list[#list + 1] = j end
	end
	local function each(fn)
		for _, j in ipairs(list) do fn(j) end
	end

	local kind = spec.kind
	local asset = spec.asset

	if kind == "track" then
		each(function(j)
			put(8400000, atI, j, asset)
		end)
	elseif kind == "platform_pax" then
		-- 雨棚位置（rev 96）：`spec.roofSkipEnds` = 用户规则（去头尾）；
		--   否则每格都放（旧行为，单模块替换与既有单测依赖它）。
		local roofSet
		if spec.roof ~= nil then
			local cands = spec.roofSkipEnds and M.roofPositionsFromList(list) or list
			roofSet = M.positionSet(cands, list)
		end
		-- 地道口位置（rev 96）：`spec.addonAuto` = 按原版模板 / 用户规则；
		--   否则每格都放（旧行为）。
		local addonSet
		if spec.addon ~= nil then
			if spec.addonAuto then
				local jMin, jMax = list[1], list[#list]
				for _, j in ipairs(list) do
					if j < jMin then jMin = j end
					if j > jMax then jMax = j end
				end
				addonSet = M.positionSet(M.underpassPositions(jMin, jMax, spec.head), list)
			else
				addonSet = M.positionSet(list, list)
			end
		end
		each(function(j)
			put(7400000, atI, j, asset)
			if roofSet ~= nil and roofSet[j] then
				put(10400000, atI, j, spec.roof)
			end
			if addonSet ~= nil and addonSet[j] then
				put(10800000, atI, j, spec.addon)
			end
		end)
	elseif kind == "platform_cargo" then
		each(function(j)
			put(6400000, atI, j, asset)
		end)
	else
		return out
	end

	return out
end

-- ===== 工具函数 ==============================================================

function M.countTable(t)
	local n = 0
	for _ in pairs(t) do n = n + 1 end
	return n
end

--- 计算位移后的 i 范围（用于宽度上限校验）
function M.resultIRange(cells, shiftFrom, delta)
	local lo, hi = nil, nil
	for _, c in ipairs(cells) do
		local i = (c.i >= shiftFrom) and (c.i + delta) or c.i
		if lo == nil or i < lo then lo = i end
		if hi == nil or i > hi then hi = i end
	end
	return lo, hi
end

M.VERSION = "0.1.0"

return M
