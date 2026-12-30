-- ============================================================================
--  bg_copy2_menu.script.lua —— 「车站复制工具（第二种）」的建造页接管
-- ============================================================================
--
-- 【2026-10-21 方案 A：常驻静态卡 —— 不再重建建造窗口】
--
-- 上一代（rev 78~87）的做法：复制之后**在定义列表里运行期插一张卡**。
-- 但引擎把定义列表钉死在窗口节点上（`construction.tl:4361` 的
-- `useStateLazy(initCategories(…))`）⇒ 想让新卡出现，只能换 `meta.localKey`
-- **把整棵建造窗口子树重挂**。那条路带来的代价是连续四轮事故：
--   点车站没反应 → 卡片贴上去又被抹掉 → 手持第一个建筑 → 快捷键全废 + `length` 报错。
-- 根因见 `docs/复制车站-快捷键失效与length报错-根因分析.md`：窗口里
-- 「定义列表 ↔ 底栏参数 ↔ 设置参数面板」三者的 ref 是一次性绑定的，
-- 一重挂就有机会断一根，断了就同时表现为「快捷键全废」+「改参数时缺 length 崩脚本」。
--
-- 现在的做法（与 Blueprint 的 `saved_single.metacon` 同构，但更省）：
--   **载体 `bg_copy2_carrier.metacon` 自己就是那张卡** —— 它本来就是真实资源、
--   本来就在 `getConstructionDefinitions` 的返回数组里（上一代我们一直在"把它摘掉"）。
--   把它放进 `rail_buildings`（order 9000）后，引擎**原生**就把这张卡渲染出来
--   ⇒ 定义列表从头到尾没有变化 ⇒ **不需要重建窗口** ⇒ 上面那一整类事故消失。
--
-- 本文件现在只做四件小事：
--   ① `getConstructionDefinitions` —— **不改列表内容**：
--      · 把"载体那张定义"的**显示字段**换成"最近一次复制的车站"的（名字/图标/属性/音效），
--        复制之后心跳**就地改字段**（不重建窗口），列表下一次重渲就显示新名字；
--      · 把它的**建造目标**从"载体自己"改成**原版 con**（`rewriteCardBuildTarget`）——
--        引擎算卡片造价那条路会用 `definition.constructions` 直接建一次、绕过我们，
--        不改成 con 就会拿空载荷去调载体脚本 ⇒ 崩（10-21 实况）。
--   ② `getActionParams` —— 引擎把载体当定义来搭建造器时：
--        · 有复制载荷 ⇒ `constructions = { 载体 }` + `params.aseCopyTemplate`，
--          载体脚本把模板原样还回去（原版建造 GUI 照常预览/碰撞/造价）；
--        · 没有载荷   ⇒ 什么都不用改（定义里已经写着原版 con + 默认模板档）。
--   ③ `builtin.List` —— **精确认页**：包装体里 `react.useSelfRef()` 拿到外层
--      `ConstructionDefinitionsList` 的 ref，在 `react.onStep` 回调里
--      `node:getApi().getDefinition(i)` 逐张查 `resName` ⇒ 一次锁定载体在第几张。
--      （这是 Blueprint 的 `menu_refresh.script.lua:97-119` 同款做法。）
--   ④ 每帧心跳 —— 复制后：同步卡片显示 → **先**把载体卡点成"待应用的定义"
--      （此时火车站页不是当前子页签 ⇒ 引擎只存不应用，玩家手里的东西一点不变）
--      → 再发 `constructionMenuSetTab` 跳页 → 跳页那一帧手里**直接就是副本卡**，
--      中间一帧都不闪（见 ④ 段注释）。最后用 `carrierActive` 验收。
--
--   ★ 自动选中走过的七个坑（rev 89~94，都写成了守卫 0p 的红线）：
--     ① 超时计数**必须**用绝不清零的 `elapsed`（原来每个阶段清 `ticks` ⇒ 超时永不触发
--        ⇒ `pending` 永久卡死 ⇒ 之后每次复制都被吞掉）；
--     ② 信箱 `takeSelectRequest` **每帧无条件取**（原来只在空闲时取，一旦卡死全哑）；
--     ③ 同一张卡再点一次是**空操作**（`construction.tl:847-850` 早退）⇒
--        只有"选中位已经是它、但建造器没采纳"时才先 `onSelect(0)` 复位。
--     ④ `builtin.List` 包装体**可以** `useSelfRef()`，但 `ref:get()` **必须**放进
--        `react.onStep` 回调 —— 在包装函数体里（渲染期、节点未提交）调它会直接抛
--        `=[C]: get`（rev 90 实况：stdout 刷了上万条，全被 `pcall` 吞掉 ⇒ 一次卡都没点）。
--     ⑤ 任何"回读选中态判成败"都不可靠：渲染快照里的 `selectionIndex` 是死值。
--        唯一可信的成功判据是 `carrierActive`（`getActionParams` 真的拿到了载体定义）。
--     ⑥ **不要猜"哪一份列表是火车站页"**：rev 89 按排序猜、rev 90 按数量猜、
--        rev 91 按新鲜度猜、rev 92 挨个试 —— 每试错一次引擎就真的把手里的建筑换成那张卡
--        （用户 10-21 第五次实测："先手持第三张 → 闪到一个不认识的建筑 → 才闪到副本卡"）。
--        正解是 ③ 的 `getDefinition` 精确反查，一次点中。
--     ⑦ **点卡必须发生在跳页之前**：跳页那一帧 `setActiveChildIndex` 会把
--        `childrenData[..].activeDefinition` 直接交给建造器（`construction.tl:2684-2685`）；
--        反过来先跳再点，跳页那一帧必然先塞进列表 autoresize 选出的卡
--        （`construction.tl:613-618`）⇒ 玩家看到"闪一下"。预置之后是**一步到位**。
--
-- ⚠️ 仍然**不参与** recipe 全局替换（`ReplaceRecipe` 是单槽，Blueprint 占着）——
--   见 `docs/与Blueprint冲突-根因与修复方案.md`。
-- ============================================================================

local react = ug_require "::/gui/main/react.lua"
local constructionUi = ug_require "::/gui/construction/construction_react_util.tl"
local builtin = ug_require "::/gui/main/builtin.lua"
-- ★ 必须显式 require：`game_react_globals` **不是** mod 沙盒里的全局变量
--   （rev 78-80 就是漏了这行、又被 pcall 吞掉 ⇒ 一直以为"窗口容器未就绪"）。
local game_react_globals = ug_require "::/gui/main/game_react_globals.tl"

-- 共享载荷（工具脚本 publish、这里读；两处都用**绝对路径** ug_require ⇒ 同一张表）
local copy2 = nil
do
	local ok, m = pcall(function() return ug_require "advanced_station_editor::/bg_editor/bg_copy2.lua" end)
	if ok and type(m) == "table" then copy2 = m end
end
if copy2 == nil then
	debugPrint("[ASE] copy2：拿不到 bg_editor/bg_copy2.lua ⇒ 副本卡片不会工作（工具仍可用，但只到'复制'这一步）")
end

--- 卡片所在的分类（必须是**静态**分类，卡片才会被原生渲染出来）。
local CARD_CATEGORY = "rail_buildings"

--- 卡片所在页签的**下标**：`initCategories` 的建造顺序 ROAD=1 / RAIL=2 / …
--- （`constructionMenuSetTab` 只按**下标**取分类，`construction.tl:4862`）
local RAIL_TAB_INDEX = 2
--- 同上，`menu.construction.<小写菜单>.<category>`（`construction.tl:4023`）= 列表身份。
local RAIL_SUBLIST_ID = "menu.construction.rail." .. CARD_CATEGORY

--- 没有载荷时这张卡建的"默认车站"：原版模块化车站（客运、默认参数）。
--   资源名取证：`bg_ops.lua` 的宽版车站前缀表（`{ prefix = "::/", suffix = "…/modular_station" }`）
--   与 `modular_station.con.lua` 的路径逐字一致。
local DEFAULT_CON = "::/stations/rail/modular_station/modular_station.con"

--- 空载时的默认模板档位（原版 con 一共 12 个模板，`constructionTemplate` 是**零基下标**）：
---   0/1 = A 年代客运（头/非头）、2/3 = B、4/5 = C、6 以后是货运。
---   ★ 必须用"非尽头"那一档（0/2/4）：尽头站（head）只有半边站台，
---     玩家空手点这张卡时得到的是"一座完整车站"，不是半个。
local function defaultTemplateIndex()
	local year = 0
	pcall(function() year = api.engine.util.getYear() or 0 end)
	if year < 1950 then return 0 end
	if year < 1990 then return 2 end
	return 4
end

-- ===== 小工具 ================================================================

local function shallow(t)
	local r = {}
	for k, v in pairs(t or {}) do r[k] = v end
	return r
end

--- 去掉 `.con` 后缀，便于"资源名 ↔ 建筑定义 resName"直接比。
local function stripCon(name)
	local s = tostring(name or "")
	return (s:gsub("%.con$", ""))
end

--- 在定义列表里找"源车站"那一条（继承名字/图标/属性/音效/metadata）。
local function findSourceDefinition(definitions, payload)
	local key = stripCon(payload.constructionFileName)
	for _, d in ipairs(definitions or {}) do
		if d ~= nil and stripCon(d.resName) == key then return d end
	end
	if payload.name ~= nil then
		for _, d in ipairs(definitions or {}) do
			if d ~= nil and d.name == payload.name then return d end
		end
	end
	return nil
end

--- 认出"建造定义列表"这个 `builtin.List`。
--   ⚠️ **不能**用 `params.meta.tag` 认：`builtin.List` 是 withUserdata 的，
--      `makeUserdata` 会剥掉 `meta`（`react.lua:155-186`）⇒ 判据永远为假。
--   ⚠️ 这里不套 pcall：每次列表渲染都跑，而且拿到的是 makeUserdata **之前**的普通表。
local function isDefinitionsList(params)
	if params == nil or type(params) ~= "table" then return false end
	return params.onSelect ~= nil
		and params.deselectAllowed == true
		and params.keepSelectedVisible == true
		and params.addKeyBindingHintDisplay == true
end

-- ===== ① 卡片显示：跟着"最近一次复制"走（只改字段，不重建窗口）=============

--- 引擎算出来的那一份定义数组（每次重算都会换，见 `syncCardVisuals` 的注释）。
local allDefs = nil
--- 载体那张定义对象（引擎冻结进列表的就是它本身 ⇒ **就地改字段**列表就会显示新值）。
local cardDef = nil
--- 已经把哪一版载荷画到卡片上了（`copy2.revision()`）。
local cardRev = -1
--- 载体自己的原始显示字段（第一次看到时抄下来；载荷清空后要还原）。
local BASE = nil

local function rememberBase(def)
	if BASE ~= nil then return end
	BASE = {
		name = def.name,
		description = def.description,
		icon = def.icon,
		previewIcon = def.previewIcon,
		attributes = def.attributes,
		cargoTypeSet = def.cargoTypeSet,
		metadata = def.metadata,
		builderAudioRes = def.builderAudioRes,
		costsYearProgression = def.costsYearProgression,
	}
end

--- 在定义列表里找"默认那档原版客运站"（= 空载时这张卡要长成的样子）。
--   判据用 `constructionTemplate`：原版 con 的每个模板在定义里都带
--   零基下标（`construction_react_util.tl:1094`），正好等于 `defaultTemplateIndex()`。
--   ⚠️ 不能用名字认：6 张客运卡里 A/B/C 三个年代的"Passenger Station"同名。
local function findDefaultDefinition(definitions)
	if definitions == nil then return nil end
	local key = stripCon(DEFAULT_CON)
	local want = defaultTemplateIndex()
	for _, d in ipairs(definitions) do
		if d ~= nil and stripCon(d.resName) == key and d.constructionTemplate == want then
			return d
		end
	end
	return nil
end

--- 载体卡片在**火车站建筑页**里的可见位次（1 基）与该页的可见卡片总数。
--   nil = 还没算出来（列表还没建 / 定义里读不到分类）。
local cardPos = nil
local cardVisible = nil

--- 算出载体在火车站建筑页里的**可见位次**（1 基）与该页的可见卡片总数。
--
--   完全在本地按引擎的排序 + **过滤**规则算，**不碰任何节点 api**：
--     · 排序：`construction_react_util.tl` 的 `getMenuCategories` 按
--       `(order 升序, 同 order 按 name)` 排，再按 `category` 分组；
--     · 过滤：`construction.tl:581-608` 的 `getNewState` 只把
--       **availability 年份放行**的定义放进列表（`yearFrom == 0 or yearFrom <= year` 且
--       `yearTo == 0 or yearTo > year`），`onSelect(key)` 用的是 `refDefinitions[key]`
--       —— 也就是**过滤之后**的下标。
--
--   ★ rev 89 只算了"全量排序"，把 28 当成"这一页有 28 张卡"⇒ 实际列表因为年份过滤
--     只剩 20 出头 ⇒ 数量永远对不上 ⇒ 一次都没点中（用户 10-21 实测第二、三次复制）。
--     所以这里必须**同时算可见位次**。
local function railCardPlan(defs, year)
	if defs == nil or copy2 == nil then return nil end
	local items = {}
	for _, d in ipairs(defs) do
		if d ~= nil and d.menuCategory ~= nil and type(d.menuCategory.categories) == "table" then
			for _, c in ipairs(d.menuCategory.categories) do
				if c ~= nil and c.category == CARD_CATEGORY then
					items[#items + 1] = { def = d, order = c.order or 0 }
					break
				end
			end
		end
	end
	if #items == 0 then return nil end
	table.sort(items, function(a, b)
		if a.order == b.order then return tostring(a.def.name) < tostring(b.def.name) end
		return a.order < b.order
	end)
	local visible, pos = 0, nil
	for _, it in ipairs(items) do
		local av = it.def.availability
		local okYear = true
		if type(av) == "table" then
			local yf, yt = av.yearFrom or 0, av.yearTo or 0
			okYear = (yf == 0 or yf <= year) and (yt == 0 or yt > year)
		end
		if okYear then
			visible = visible + 1
			if pos == nil and it.def.resName == copy2.CARRIER then pos = visible end
		end
	end
	return pos, visible
end

--- 把"最近一次复制的车站"的显示字段写到卡片定义上。
--   ⚠️ 这是**就地改字段**，不是重建列表：引擎冻结的数组里存的就是 `cardDef` 这张表
--      （`getMenuCategories` 只在 `#menuCategory.categories > 1` 时才 shallowCopy），
--      列表项下一次重渲（选中/悬停都会触发）就会读到新名字/新图标。
--      ⇒ 复制之后"跳页签 + 选中"那一步同时完成了"外观刷新"，不需要任何重建。
--
--   三种状态：
--     · 有载荷 + 找得到源车站定义 ⇒ 名字/图标/属性全跟源车站（玩家看到的就是刚复制的样子）
--     · 有载荷 + 找不到源定义   ⇒ 至少用载荷自带的名字/描述，图标留给载体
--     · 没有载荷               ⇒ **显示成原版客运站**（与「②没有载荷就走原版 con」对齐，
--                                否则卡片写着"已保存的车站"却摆出一座原版车站，玩家会以为出错）
local function syncCardVisuals(force)
	if cardDef == nil or BASE == nil or copy2 == nil then return end
	local rev = copy2.revision()
	if not force and rev == cardRev then return end
	local p = copy2.get()
	local usable = copy2.isUsable(p)
	local src = nil
	if usable and allDefs ~= nil then
		src = findSourceDefinition(allDefs, p)
	elseif allDefs ~= nil then
		src = findDefaultDefinition(allDefs)      -- 空载 ⇒ 借原版客运站的外观
	end
	local name = (usable and p.name) or (src ~= nil and src.name) or BASE.name
	local desc = (usable and p.description) or (src ~= nil and src.description) or BASE.description
	cardDef.name = name
	cardDef.description = desc
	cardDef.icon = (src ~= nil and src.icon) or BASE.icon
	cardDef.previewIcon = (src ~= nil and src.previewIcon) or BASE.previewIcon
	cardDef.attributes = (src ~= nil and src.attributes) or BASE.attributes
	cardDef.cargoTypeSet = (src ~= nil and src.cargoTypeSet) or BASE.cargoTypeSet
	cardDef.metadata = (src ~= nil and src.metadata) or BASE.metadata
	cardDef.builderAudioRes = (src ~= nil and src.builderAudioRes) or BASE.builderAudioRes
	if src ~= nil then
		cardDef.costsYearProgression = src.costsYearProgression
	end

	-- ⚠️ 已知问题（rev 102 曾尝试修、已回退，见 README）：有载荷时这张卡的定义里
	--   仍带着载体自己的 `params`（tracks/length/…），引擎据此给卡片挂一个「设置」窗口，
	--   而建造实际走模板里的 `entryParams` ⇒ 玩家改了不生效（空窗口）。
	--   回退原因：把 `params` 置空 + `heightAdjustable = false` 会连带失去 `,` / `.` 调高度。
	cardRev = rev
	debugPrint("[ASE] copy2：卡片显示 ← " .. tostring(cardDef.name)
		.. "（载荷 rev " .. tostring(rev)
		.. (usable and (src ~= nil and "，已继承源车站外观" or "，找不到源定义 ⇒ 只换名字")
			or "，无载荷 ⇒ 显示成原版客运站") .. "）")
end

--- 把"载体定义"的**建造目标**从"载体自己"改成**原版 con**。
--
--   ⚠️ 这一步不是锦上添花，是**必须的**。引擎有一条路会拿着定义里的
--      `constructions` 直接去建一次，完全绕过 `getActionParams`（我们唯一的注入点）：
--
--        `construction.tl:3612-3673` —— 为了给卡片算造价/属性，走
--          `api.engine.util.construction.getConstructionResult(definition.constructions[1],
--                                                            definition.constructionTemplate, …)`
--        而这边的 params = `getGlobalConstructionParams()` + 面板当前值，
--        **永远不可能**带 `aseCopyTemplate` ⇒ 载体脚本拿不到载荷 ⇒ 返回 nil
--        ⇒ 引擎读 `result.constructions` 当场崩：
--          "Value is not a table [key = constructions]"（用户 10-21 报的那条红字）。
--        （metacon 定义天生 `constructions = { 自己 }`，见 `addMetaConstruction`。）
--
--   改成原版 con 之后：
--     · 空载：这张卡**原生**就是一座原版客运站，预览/造价/属性/落点全部走原版路径；
--     · 有载荷：`copy2_applyBuilderPayload` 在 `getActionParams` 里再把 builder 改回
--       「载体 + 载荷」——真正建造走那条，这条属性查询路继续用原版 con，互不干扰。
--
--   唯一代价：卡片的造价显示永远是原版车站的量级（不显示副本的造价），可接受。
local function rewriteCardBuildTarget(def)
	def.constructions = { DEFAULT_CON }
	-- 零基下标；0/2/4 = 客运非尽头站（见 defaultTemplateIndex 的注释）
	def.constructionTemplate = defaultTemplateIndex()
end

--- `getConstructionDefinitions` 的包装。
--   ★ **原样返回**：既不摘载体，也不加卡片 —— 载体自己就是那张卡。
--     这是方案 A 与上一代最本质的差别：列表内容永远不变 ⇒ 永远不会触发重建。
--   ⚠️ 必须是 `local`：mod 沙盒禁止全局（守卫 0b 盯着）。
local function copy2_decorateDefinitions(definitions)
	if copy2 == nil or type(definitions) ~= "table" then return definitions end
	allDefs = definitions
	for _, d in ipairs(definitions) do
		if d ~= nil and d.resName == copy2.CARRIER then
			cardDef = d
			rememberBase(d)
			pcall(rewriteCardBuildTarget, d)
			pcall(syncCardVisuals, true)
			break
		end
	end
	-- ★ 必须**在这里**算下标：调用方紧接着就会跑 `getMenuCategories`，
	--   而它分组之后会把每个定义的 `menuCategory` 置 nil（源码原文）⇒ 之后就数不出来了。
	--   同时必须带**年份**算：列表只放行 availability 放行的定义（见 `railCardPlan`）。
	local year = 0
	pcall(function() year = api.engine.util.getYear() or 0 end)
	local pos, visible = railCardPlan(definitions, year)
	if pos ~= nil then
		cardPos, cardVisible = pos, visible
	elseif cardVisible == nil then
		-- 算不出来（这一次拿到的是**已经被分组置空**的旧数组）⇒ 保留上一次的好结果，
		-- 别用 nil 覆盖它（否则候选只剩"最后几张"，容易点到别的 mod 的卡）。
		cardPos, cardVisible = nil, visible
	end
	return definitions
end

-- ===== ② 建造动作：有载荷走模板，没载荷走原版客运站 ==========================

--- 最近一次"建造器注入"的结论（自动选中靠它判断到底生没生效）。
local lastActionNote = nil

--- 载体是不是已经成了"当前活动定义"。
--   ★ 这是**唯一可信的"选中真的生效了"的证据**：只有引擎真把载体拿去建时，
--     `copy2_applyBuilderPayload` 才会被调到（`getActionParams` 里带 `definition.resName == CARRIER`）。
--     自动选中的 verify 阶段只认这个标志，不再看 `lastActionNote`（那玩意儿会被超时清理掉）。
local carrierActive = false

--- `getActionParams` 的包装：只处理"载体这张卡"，别的定义原样放行。
local function copy2_applyBuilderPayload(definition, action)
	if type(definition) ~= "table" or copy2 == nil or definition.resName ~= copy2.CARRIER then
		return action
	end
	local builder = action ~= nil and action.constructionActionParams ~= nil
		and action.constructionActionParams.constructionBuilder or nil
	if builder == nil then return action end     -- 不是建造动作 ⇒ 别碰
	carrierActive = true

	local p = copy2.get()
	local ok, err = pcall(function()
		if copy2.isUsable(p) then
			-- ① 有载荷：让引擎去问**载体**要模板（-1 = 不用废弃的 constructionTemplates 数组）
			builder.constructions = { copy2.CARRIER }
			builder.constructionTemplate = -1
			-- params 会**原样**交到载体的 createTemplateFn（读 params.aseCopyTemplate）；
			-- 其余 GUI 参数（rotation / height 等）原样保留。
			local params = shallow(builder.params)
			params.aseCopyTemplate = p.template
			builder.params = params
		else
			-- ② 没有载荷：这张卡就是一间**原版客运站**（默认设置）。
			--    `builder.params` 里的 tracks/length/trackType/catenary 由卡片定义提供
			--    （载体 metacon 声明了与原版相同的参数表），引擎照常算预览/造价。
			builder.constructions = { DEFAULT_CON }
			builder.constructionTemplate = defaultTemplateIndex()
		end
	end)
	if not ok then
		debugPrint("[ASE] copy2：注入建造器失败（已吞，避免崩掉建造页）: " .. tostring(err))
		return action
	end

	local note = copy2.isUsable(p)
		and ("payload-rev-" .. tostring(p.id))
		or ("default-" .. tostring(builder.constructionTemplate))
	if note ~= lastActionNote then
		lastActionNote = note
		if copy2.isUsable(p) then
			debugPrint("[ASE] copy2：建造器注入 ⇒ 副本卡片（载荷 rev " .. tostring(p.id) .. "）")
		else
			debugPrint("[ASE] copy2：建造器注入 ⇒ 默认客运站（尚无复制载荷，模板档 "
				.. tostring(builder.constructionTemplate) .. "）")
		end
	end
	return action
end

-- ===== ②b 诊断：快捷键到底有没有被引擎注册 ===================================

--- 引擎把「建造快捷键」做成一张动作表（取证 `construction_react_util.tl`）：
---   :3717 `addStepValueInputActionHandlers("height", …, "constructRaise", "constructLower")`
---   :3718 `addStepValueInputActionHandlers("rotation", …, "constructOpt1", "constructOpt2")`
---   :3961 `if next(inputActionToName) ~= nil then actionParams.inputActions = …`
--- 一个 handler 都没注册时，返回表里**根本没有 `inputActions`**。
--- 那些注册全写在 `if definition and refParams:get() and bottomBarApi` 门槛里
--- ⇒ 门槛不过 = m/n、`,`/`.` 全失效（面板本身还能用）。
--- 这条日志用来一次判死"是不是门槛没过"。
local hotkeyNotes = {}

local function noteHotkeyGate(definition, action)
	local ca = action ~= nil and action.constructionActionParams or nil
	if ca == nil or ca.constructionBuilder == nil then return end
	local acts = ca.inputActions
	local hasRot = acts ~= nil and acts["constructOpt1"] ~= nil
	local hasHeight = acts ~= nil and acts["constructRaise"] ~= nil
	local key = tostring(definition ~= nil and definition.resName or "?")
		.. "|" .. tostring(hasRot) .. "|" .. tostring(hasHeight)
	if hotkeyNotes[key] then return end
	if #hotkeyNotes > 64 then hotkeyNotes = {} end
	hotkeyNotes[key] = true
	if hasRot and hasHeight then
		debugPrint("[ASE] copy2：快捷键闸门 ok（" .. key .. "）")
	else
		debugPrint("[ASE] copy2：★ 快捷键闸门 未通过 —— " .. key
			.. "（参数面板与列表的 ref 没接上：m/n、,/. 会全部失效，"
			.. "改面板参数还可能缺 length 让原版车站脚本抛错）")
	end
end

-- ===== ③ 精确认页：用列表自己的 api 逐张查 `resName` =========================
--
--   ★★ 2026-10-21 第五次实测后的定案：**不再猜、不再扫** ★★
--
--   前四版（rev 89~92）失败与闪烁的**唯一**根源是「认不出哪一份 `builtin.List`
--   是火车站页」—— rev 89 按排序猜下标、rev 90 按卡片数猜、rev 91 按新鲜度猜、
--   rev 92 干脆挨个试。每试错一次，引擎就**真的**把手里的建筑换成那张卡 ⇒
--   玩家看到「手选第三张 → 一个不认识的建筑 → 副本卡」。
--   （README 里"复制后手持第一张/原版车站/上次手选的那张"全是这一个根因。）
--
--   正解在 Blueprint 的源码里（`content/blueprint/menu_refresh.script.lua:97-119`，
--   2026-10-21 核对）：
--     · `builtin.List` 的包装体虽然跑在 `ConstructionDefinitionsList` 的 recipe ctx
--       里，但**可以合法调用 `react.useSelfRef()`** —— 拿到的是那个外层节点的 ref；
--     · 有了节点就能 `node:getApi()`，而 `ConstructionDefinitionsList` 的 api 里有
--         `getDefinition(i)` → 第 i 张卡的**定义本身**（含 `resName`）
--         `getListId()`      → `params.tabId`（= 我们一直拿不到的"这页是谁"）
--       ⇒ 逐张查 `resName == 载体`，**一次锁定精确下标**，零猜测、零误点。
--
--   ★★ `ref:get()` 只能在 `react.onStep` 的**回调里**调 ★★
--     `builtin.List` 的包装函数体是在**渲染期**执行的 —— 那时节点还没提交，
--     `ref:get()` 会从 C++ 直接抛 `=[C]: get`（rev 90 实况：stdout 里刷了上万条，
--     全被 `pcall` 吞掉 ⇒ 判据全瞎 ⇒ 一次卡都没点）。`onStep` 回调在**提交之后**
--     执行，ref 已经绑定好。Blueprint 也正是这么写的。
--
--   ⇒ 铁律（守卫 0p 已钉死）：
--     ① `builtin.*` 包装体里**只允许 `use*()`、绝不允许 `ref:get()`**；
--     ② 任何 `ref:get()` 都必须写在 `react.onStep` 的回调里；
--     ③ 心跳（`WindowContainerDelegate` 的 onStep）是**渲染之外**的上下文，
--        在那里 `ref:get()` 同样不可靠 ⇒ 心跳只读这里写好的**纯数据**登记。

--- 当前帧号（`driveWindow` 每帧 +1）——心跳与列表登记共用同一把尺子。
local frameNo = 0

--- 火车站页那份列表的"活登记"（由它自己的 onStep 刷新，心跳只读）。
--   params = 该列表这一帧的 params（`onSelect` 是引擎侧的稳定闭包）
--   index  = 载体卡在**该列表**里的 1 基下标（= `refDefinitions` 过滤后的下标）
--   count  = 该列表的卡片数（诊断）
--   listId = `getListId()`（诊断：正常情况下应该是 RAIL_SUBLIST_ID 的尾部）
--   frame  = 最后一次确认的帧号（心跳用它判"这份登记还作不作数"）
local railList = nil

--- 每帧的扫描流水（诊断用）：这个列表几张卡 / 含不含载体。
--   键 `frame` 变了就整表重来，避免无限增长。
local scanLog = { frame = -1 }

local function noteScan(count, isRail)
	if scanLog.frame ~= frameNo then scanLog = { frame = frameNo } end
	scanLog[#scanLog + 1] = { count = count, rail = isRail }
end

local function describeLists()
	if scanLog.frame ~= frameNo or #scanLog == 0 then
		return "(这一帧没有任何定义列表在渲染)"
	end
	local parts = {}
	for i = 1, math.min(#scanLog, 8) do
		local e = scanLog[i]
		parts[#parts + 1] = tostring(e.count) .. "张" .. (e.rail and "★载体" or "")
	end
	return table.concat(parts, " ")
end

--- 把某份列表的"载体在第几张"扫出来。
--   返回 下标 或 nil（这份列表里没有载体 ⇒ 不是火车站页）。
local function locateCarrier(listApi, count)
	if listApi == nil or copy2 == nil then return nil end
	for i = 1, count do
		local d = nil
		pcall(function() d = listApi.getDefinition(i) end)
		if type(d) == "table" and d.resName == copy2.CARRIER then return i end
	end
	return nil
end

-- ===== ④ 自动选中：**预置** → 跳页签 → `carrierActive` 验收 ==================
--
--   流程只有一条直线，没有任何"试错"：
--     ① `preselect` —— **在跳页之前**点中载体卡。因为火车站页此刻不是当前子页签，
--                      `updateCategoryConstructionDefinition` 只把定义存进
--                      `childrenData[...].activeDefinition`、**不应用**（`construction.tl:2862-2864`）
--                      ⇒ 玩家手里的建筑一点都不变。
--     ② `settle`    —— 等 `SELECT_SETTLE_FRAMES` 帧让火车站页自己的 onStep 上报一次，
--                      再发 `constructionMenuSetTab` 跳页。
--     ③ `click`     —— 跳页那一帧 `setActiveChildIndex` 直接把
--                      `childrenData[...].activeDefinition`（= 载体）交给建造器
--                      （`construction.tl:2684-2685`）⇒ **手里立刻就是副本卡**。
--                      这里只做 `SELECT_CLICK_WAIT` 帧后的 `carrierActive` 验收。
--
--   ★★ 为什么必须"先预置再跳"：反过来（先跳再点）跳页那一帧必然是列表 autoresize
--      选出来的**第一张卡**（`getNewState` 里 `autoSelect` ⇒ `firstEnabledIndex`，
--      `construction.tl:613-618`），等我们点中才切成副本 —— 那就是玩家看到的闪烁。
--      预置之后跳页是**一步到位**，中间一帧都不闪。
--
--   ★ "第二次起零点击"：如果 `railList` 说**当前选中的就是载体卡**且 `carrierActive`
--     已经为真（引擎本来就在注入新载荷），连点都不用点，直接跳页即可。
--
--   ★ 引擎在 `newSelectedIndex == refSelectedIndex:get()` 时**直接 return**
--     （`construction.tl:847-850`）⇒ 同一张卡再点一次是**空操作**。
--     所以只有在"选中位已经是它、但建造器没采纳"（载荷刚换）时才先 `onSelect(0)` 复位。
--
--   ★ 分页会被抢回去：ASE 自己的 insert/copy/remove 工具挂在 modules 分页上，
--     跳过去 4 秒内可能被切回来（10-21 日志实证）。所以补点阶段**不再重复跳页**，
--     就地补点；并由 `elapsed` 超时兜底。

--- 预置成功后、起跳前等几帧（让火车站页自己的 onStep 把 `activeDefinition` 上报一次）。
local SELECT_SETTLE_FRAMES = 3
--- 跳页后等几帧验收（`getActionParams` 要跑一次、列表也要重渲）。
local SELECT_CLICK_WAIT = 5
--- 同一次请求里"点了没生效"最多重来几次（每次重来都会重新起跳）。
local SELECT_RETRY_MAX = 3
--- 整个流程的上限帧数（60fps ≈ 10 秒）。
--   ⚠️ 这个计数**绝不能**在某个阶段里被清零（rev 89 就是每阶段清 `ticks` ⇒ 超时永不触发
--      ⇒ `pending` 永久卡住 ⇒ 之后每一次复制都被吞掉，用户 10-21 实测「第二次之后全废」）。
local SELECT_TIMEOUT_FRAMES = 600
--- "选中位已经是载体卡、但建造器还没采纳"时给引擎几帧自己注入，超过才复位重点。
local SELECT_CARRIER_GRACE = 8

--- 待选中流程的状态。字段：
---   stage     = "preselect" | "settle" | "click"
---   cooldown  = 还要等几帧才做下一个动作（预置后静默 / 跳页后等验收）
---   verify    = cooldown 归零时要跑一次 `carrierActive` 验收
---   elapsed   = **整个流程**已过帧数（**绝不清零**，超时只认它）
---   jumpFrame = 最后一次起跳的帧号（诊断用）
---   grace     = 选中位已是载体卡后已等的帧数
---   presel    = 本轮是否在跳页前成功预置过（只影响日志文案）
local pending = nil

local function resetSelectState()
	pending = nil
	lastActionNote = nil
end

--- 读一下"当前建造工具"的 variant（诊断用）：`rail` = 工具还在；`nil` = 被弹掉了。
local function activeToolVariant()
	local out = "nil"
	pcall(function()
		if game_react_globals == nil or game_react_globals.getDefaultToolStackApi == nil then return end
		local api_ = game_react_globals.getDefaultToolStackApi()
		if api_ == nil or api_.getActiveTool == nil then return end
		local toolDef, variant = api_.getActiveTool()
		if toolDef ~= nil and variant ~= nil then out = tostring(variant) end
	end)
	return out
end

--- 取"活着的"火车站页登记。返回 `rr` 或 `nil, 原因`。
--   判据只要三条：① 扫到过；② 3 秒内刷新过（列表不重渲也不会死，只是陈旧）；
--   ③ `params.onSelect` 还在（`builtin.List` 每次重渲都会新建 params 表）。
local function liveRailList()
	local rr = railList
	if rr == nil then return nil, "还没扫到过火车站页" end
	if (frameNo - rr.frame) > 180 then
		return nil, "登记太旧（" .. tostring(frameNo - rr.frame) .. " 帧前）"
	end
	local p = rr.params
	if p == nil or type(p.onSelect) ~= "function" then
		return nil, "params 里没有 onSelect"
	end
	return rr, nil
end

local function fireJump()
	-- ★ 按**下标**跳页签。别换回 `constructionMenuSelectTabForConstruction`：
	--   它按 resName 反查，而反查用的是**收到事件那个节点自己的** categories 闭包
	--   ⇒ 旧节点接住就报 "no construction menu entry found"（rev 83 实况）。
	pcall(react.fireEvent, nil, "constructionMenuSetTab", {
		tabIndex = RAIL_TAB_INDEX,
		sublistId = RAIL_SUBLIST_ID,
		allowStacking = false,
	})
end

--- 收尾：打诊断后清状态。
local function giveUpSelect(why)
	if pending == nil then return end
	debugPrint("[ASE] copy2：自动选中放弃 —— " .. tostring(why)
		.. "（跳页=" .. tostring(pending.jumps) .. " 次，点卡=" .. tostring(pending.clicks)
		.. " 次，工具=" .. activeToolVariant()
		.. "，railList=" .. (railList ~= nil
			and (tostring(railList.count) .. "张/第" .. tostring(railList.index)
				.. "/" .. tostring(frameNo - railList.frame) .. "帧前")
			or "未登记")
		.. "）⇒ 请手动点一下「已保存的车站」卡片")
	debugPrint("[ASE] copy2：这一帧的列表 = " .. describeLists())
	resetSelectState()
end

--- 每帧驱动（挂在**窗口容器**的 onStep 上，见 `installHeartbeatHost`）。
local function driveWindow()
	frameNo = frameNo + 1

	-- ① 卡片显示跟随载荷（复制后立刻改字段；列表下一次重渲就显示新名字）
	pcall(syncCardVisuals, false)
	if copy2 == nil then return false end

	-- ② 信箱：**每帧都取**。
	--    ★ 必须无条件取走：rev 89 只在 `pending == nil` 时才取 ⇒ 一旦上一轮卡死，
	--      后面每一次复制请求都被吞掉（用户 10-21 实测「第二次之后全废」）。
	local req = copy2.takeSelectRequest()
	if req ~= nil then
		carrierActive = false
		lastActionNote = nil
		-- ★ **不要**清 `railList`：`preselect` 阶段正要用上一帧的登记（见 ⑥ 段）。
		--   节点真卸载了 `onSelect` 会抛错，那里有降级。
		pending = {
			stage = "preselect", cooldown = 1, elapsed = 0, jumps = 0, clicks = 0,
			verify = false, grace = 0,
		}
		debugPrint("[ASE] copy2：收到选中请求（" .. tostring(req) .. "）⇒ 先预置选中，再跳页签")
	end
	if pending == nil then return false end

	pending.elapsed = pending.elapsed + 1
	-- ★ 超时只看 `elapsed`（任何阶段都不清零）。见 SELECT_TIMEOUT_FRAMES 的注释。
	if pending.elapsed > SELECT_TIMEOUT_FRAMES then
		giveUpSelect("超时")
		return false
	end

	-- ③ 冷却：跳页前静默 / 点卡后等验收
	if pending.cooldown > 0 then
		pending.cooldown = pending.cooldown - 1
		if pending.cooldown == 0 and pending.verify then
			pending.verify = false
			if carrierActive then
				debugPrint("[ASE] copy2：自动手持成功（跳页 " .. tostring(pending.jumps)
					.. " 次，点卡 " .. tostring(pending.clicks) .. " 次，该页 "
					.. tostring(pending.lastCount) .. " 张的第 " .. tostring(pending.lastIdx)
					.. " 张，" .. (pending.presel and "跳页前已预置 ⇒ 无中间态" or "跳页后补点")
					.. "）")
				resetSelectState()
			else
				-- 跳页后建造器没采纳：分页可能被抢回去了 / 列表换了实例 ⇒ 就地补点一次
				--   ⚠️ 这里**不要再 fireJump**：跳页本身还会 push 一次 ConstructionTool，
				--      把工具栈搅乱；此时火车站页通常已经在前台，直接点卡就行。
				pending.retries = (pending.retries or 0) + 1
				if pending.retries <= SELECT_RETRY_MAX then
					debugPrint("[ASE] copy2：跳页后建造器没采纳载体（第 " .. tostring(pending.retries)
						.. " 次）⇒ 就地补点")
					pending.stage = "click"
					pending.cooldown = 1
					pending.presel = false
				else
					giveUpSelect("补点 " .. tostring(pending.retries) .. " 次都没生效")
				end
			end
		end
		return false
	end

	-- ④ 预置选中：**在跳页之前**就把载体的 `activeDefinition` 递上去
	--
	--   ★★ 这是"复制后直接手持副本卡、中间一次都不闪"的唯一办法。
	--   引擎 `ConstructionCategory:updateCategoryConstructionDefinition`
	--   （`construction.tl:2851-2866`）在 `subListIndex ~= refActiveChildIndex:get()`
	--   时**只存不应用**（:2862-2864）⇒ 此刻点卡只会把
	--   `childrenData[railSublist].activeDefinition` 写成载体，**不会**动玩家手里的建筑。
	--   紧接着 `constructionMenuSetTab` 触发 `setActiveTab` → `setActiveChildIndex`
	--   （:2797-2808）→ `updateActiveDefinition(data.activeDefinition)`（:2684-2685）
	--   ⇒ **跳页那一帧手里就是副本卡**，没有任何中间态。
	--
	--   反过来（先跳页再点卡）必然先看到"列表 autoresize 出来的第一张/上次那张"，
	--   等我们点中才切到副本 —— 那就是用户看到的闪烁。
	if pending.stage == "preselect" then
		local rr, why = liveRailList()
		if rr == nil then
			debugPrint("[ASE] copy2：没有活的火车站页登记（" .. tostring(why)
				.. "）⇒ 退化为「跳页后再点卡」，会有一帧切换")
			pending.stage = "settle"
			pending.cooldown = 1
			return false
		end
		local p = rr.params
		if p.selectionIndex == rr.index and carrierActive then
			-- 手里本来就是副本卡（第二次之后）⇒ 连点都不用点
			debugPrint("[ASE] copy2：预置命中 —— 手里已经是副本卡（0 次点击）⇒ 直接跳页")
			pending.presel = true
			pending.stage = "settle"
			pending.cooldown = SELECT_SETTLE_FRAMES
			return false
		end
		if p.selectionIndex == rr.index then
			-- 选中位已经是它、但建造器没采纳（载荷刚换）⇒ 引擎会早退（:847-850），先复位
			pcall(p.onSelect, 0)
		end
		local ok = pcall(p.onSelect, rr.index)
		pending.clicks = pending.clicks + 1
		pending.lastCount, pending.lastIdx = rr.count, rr.index
		if ok then
			debugPrint("[ASE] copy2：预置选中 —— 该页 " .. tostring(rr.count) .. " 张的第 "
				.. tostring(rr.index) .. " 张（listId=" .. tostring(rr.listId)
				.. "，登记 " .. tostring(frameNo - rr.frame) .. " 帧前）⇒ 起跳")
			pending.presel = true
			pending.stage = "settle"
			pending.cooldown = SELECT_SETTLE_FRAMES
		else
			debugPrint("[ASE] copy2：预置选中失败（列表节点已卸载）⇒ 退化为「跳页后再点卡」")
			railList = nil
			pending.stage = "settle"
			pending.cooldown = 1
		end
		return false
	end

	-- ⑤ 起跳（预置成功的话，跳过去直接就是副本卡）
	if pending.stage == "settle" then
		fireJump()
		pending.jumps = pending.jumps + 1
		pending.stage = "click"
		pending.jumpFrame = frameNo
		pending.grace = 0
		-- 预置成功 ⇒ 只在跳页后验收一次（`verify`）；
		-- 预置失败（火车站页列表当时不存在）⇒ 跳页会**新建**列表，
		--   给它 2 帧创建 + 重渲，然后走 ⑥ 段补点（这一路必然有 1 帧切换）。
		pending.verify = pending.presel == true
		pending.cooldown = pending.presel and SELECT_CLICK_WAIT or 2
		return false
	end

	-- ⑥ 兜底（只在"预置没成功"或"跳页后没采纳"时才会走到这里）：
	--   此时火车站页通常已经在前台 ⇒ 精确下标点一次，下一帧就生效。
	local rr = liveRailList()
	if rr == nil then return false end
	local p = rr.params

	-- ⑦ 已经选中载体卡 ⇒ 引擎本来就在注入新载荷，**不用点**（第二次起零闪烁）
	if p.selectionIndex == rr.index then
		if carrierActive then
			debugPrint("[ASE] copy2：自动手持成功（本来就在副本卡上 ⇒ 0 次点击，零闪烁）")
			resetSelectState()
			return false
		end
		pending.grace = (pending.grace or 0) + 1
		if pending.grace <= SELECT_CARRIER_GRACE then return false end
		pcall(p.onSelect, 0)          -- 复位一次，强制引擎重走注入链
	end

	-- ⑧ 出枪：精确下标，一次点中
	carrierActive = false
	local ok = pcall(p.onSelect, rr.index)
	pending.clicks = pending.clicks + 1
	pending.lastCount, pending.lastIdx = rr.count, rr.index
	debugPrint("[ASE] copy2：点卡 —— 该页 " .. tostring(rr.count) .. " 张的第 "
		.. tostring(rr.index) .. " 张（listId=" .. tostring(rr.listId)
		.. "，第 " .. tostring(pending.clicks) .. " 次）")
	if not ok then
		debugPrint("[ASE] copy2：点卡抛错（列表节点可能已卸载）⇒ 下一帧会重新登记")
		railList = nil
		pending.cooldown = 1
		return false
	end
	pending.verify = true
	pending.cooldown = SELECT_CLICK_WAIT
	return false
end

-- ===== ⑤ 安装 ================================================================

--- 心跳宿主：包 `builtin.WindowContainerDelegate`（游戏**真正调用**的窗口容器，
--   `game.tl:415`）。容器节点是**永生**的 ⇒ 心跳不会断，也不需要注销
--   （引擎本来就没有注销接口）。
---   ⚠️ **不要**挂 `builtin.WindowContainer`：那是死代码（全仓库只有它自己的声明）。
---   ⚠️ `react.onStep` **不是** hook 槽，而是"给当前节点登记本帧回调"
---      （`react.lua:521-524`）⇒ 引擎每次渲染都重新收集 ⇒ **每次渲染都必须无条件调**。
local heartbeatInstalled = false
local listPatchInstalled = false
--- 列表补丁是否已经命中过一次 / 是否装崩了（只用来限流那两条日志）。
local listHits = false
local listPatchFailed = false
local installed = false

local function installHeartbeatHost()
	if heartbeatInstalled then return end
	if builtin == nil or type(builtin.WindowContainerDelegate) ~= "function" then
		debugPrint("[ASE] copy2：builtin.WindowContainerDelegate 不可用 ⇒ 没有每帧心跳（不会自动选中卡片）")
		return
	end
	heartbeatInstalled = true
	local originalContainer = builtin.WindowContainerDelegate
	builtin.WindowContainerDelegate = function(params, ...)
		pcall(function() react.onStep(driveWindow) end)
		return originalContainer(params, ...)
	end
end

local function installListPatch()
	if listPatchInstalled then return end
	if builtin == nil or builtin.List == nil then
		debugPrint("[ASE] copy2：builtin.List 不存在 ⇒ 无法自动选中卡片")
		return
	end
	listPatchInstalled = true
	local originalList = builtin.List
	builtin.List = function(params, ...)
		if isDefinitionsList(params) then
			local ok, err = pcall(function()
				-- ★★ 这个包装体跑在 `ConstructionDefinitionsList` 的 recipe ctx 里 ★★
				--   ⇒ 允许 `react.useSelfRef()`（拿到那个外层节点的 ref，Blueprint 同款）；
				--   ⇒ **禁止**在这里 `ref:get()`（节点还没提交，C++ 侧直接抛 `=[C]: get`）。
				local selfRef = react.useSelfRef()
				local children = params.children
				local count = (type(children) == "table") and #children or 0
				react.onStep(function()
					-- 平时每 15 帧保活一次（让心跳能判"这份登记还新不新"）；
					-- 需要自动选中时每帧都扫（`pending ~= nil`）。
					if pending == nil and (frameNo % 15) ~= 0 then return end
					-- 本帧已经找到火车站页了 ⇒ 后面的列表不用再扫（省 80% 的 getDefinition 调用）
					if railList ~= nil and railList.frame == frameNo then return end
					if copy2 == nil then return end
					local node = nil
					if not pcall(function() node = selfRef:get() end) then return end
					if node == nil then return end
					local listApi = nil
					pcall(function() listApi = node:getApi() end)
					if listApi == nil then return end
					local index = locateCarrier(listApi, count)
					noteScan(count, index ~= nil)
					if index == nil then return end      -- 这份列表里没有载体 ⇒ 不是火车站页
					local listId = nil
					pcall(function() listId = listApi.getListId() end)
					railList = {
						params = params, index = index, count = count,
						listId = listId, frame = frameNo,
					}
				end)
			end)
			if not ok then
				if not listPatchFailed then
					listPatchFailed = true
					debugPrint("[ASE] copy2：★ 列表补丁装不上 ⇒ 自动选中不可用（"
						.. tostring(err) .. "）—— 请手动点卡片")
				end
			elseif not listHits then
				listHits = true
				debugPrint("[ASE] copy2：列表补丁已命中建造定义列表（自动选中就绪）")
			end
		end
		return originalList(params, ...)
	end
end
local M = {}

--- `react-replacement-config` 的 `doReplaceFn`（GUI 初始化、recipe 执行之前调）。
M.install = function(replacementApi)
	if copy2 == nil then
		debugPrint("[ASE] copy2：install 前置条件缺失 ⇒ 跳过（副本卡片不可用）")
		return
	end
	if installed then return end
	installed = true
	pcall(installHeartbeatHost)
	pcall(installListPatch)

	debugPrint("[ASE] copy2：环境自检 —— game_react_globals=" .. tostring(game_react_globals ~= nil)
		.. " 心跳宿主=" .. tostring(builtin ~= nil and builtin.WindowContainerDelegate ~= nil)
		.. " 载体=" .. tostring(copy2.CARRIER))

	local originalDefinitions = constructionUi.getConstructionDefinitions
	if originalDefinitions ~= nil then
		constructionUi.getConstructionDefinitions = function(...)
			local ok, defs = pcall(originalDefinitions, ...)
			if not ok or type(defs) ~= "table" then return defs end
			local ok2, out = pcall(copy2_decorateDefinitions, defs)
			return (ok2 and type(out) == "table") and out or defs
		end
	else
		debugPrint("[ASE] copy2：getConstructionDefinitions 不存在 ⇒ 卡片显示无法跟随复制（引擎改过接口？）")
	end

	local originalActionParams = constructionUi.getActionParams
	if originalActionParams ~= nil then
		constructionUi.getActionParams = function(definition, ...)
			local ok, action = pcall(originalActionParams, definition, ...)
			if not ok then return action end
			pcall(noteHotkeyGate, definition, action)
			local ok2, out = pcall(copy2_applyBuilderPayload, definition, action)
			return (ok2 and out ~= nil) and out or action
		end
	else
		debugPrint("[ASE] copy2：getActionParams 不存在 ⇒ 建造器注入不可用（引擎改过接口？）")
	end

	debugPrint("[ASE] copy2：建造页接管已安装（方案 A：常驻静态卡，不重建窗口、不占 recipe 替换槽；载体 "
		.. tostring(copy2.CARRIER) .. "）")

	-- ★ 诊断：确认猴补丁落在**引擎真正使用的那张模块表**上（路径归一化问题的老坑）。
	pcall(function()
		local alt = ug_require "/gui/construction/construction_react_util.tl"
		debugPrint("[ASE] copy2：模块表身份 —— 补丁表=" .. tostring(constructionUi)
			.. " 引擎风格路径=" .. tostring(alt)
			.. " 同表=" .. tostring(alt ~= nil and alt == constructionUi))
	end)
end

function data()
	return M
end

return M
