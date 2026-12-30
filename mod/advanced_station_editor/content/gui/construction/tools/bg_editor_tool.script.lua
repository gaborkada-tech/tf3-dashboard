--[[----------------------------------------------------------------------------
bg_editor_tool.script.lua —— 自定义工具（GUI 侧）

提供两个工具的 getDefinition + 两个自定义动作 Recipe：
  getDefinition_insert  → 分页「编辑器」里的「插入模块列」
  getDefinition_replace → 分页「编辑器」里的「替换模块列」

为什么用 construction_tool（原版同款机制，参考 gui/construction/tools/
industry_greenify_tool.script.tl）：
  · RegisterCustomSelectorBasedActionRecipe 提供 filter/onHover/onSelect 三件套
    ⇒ 能"限定只能选车站 + 悬浮给提示 + 点击执行"，不需要写自定义界面；
  · menuCategory 指向我们新建的分页 modules_editor ⇒ 出现在车站配置页。

★★ 路线 B（2026-10-12）：**定义里不再带任何 params** ★★
  参数过去放在原版建造参数窗口（左栏「设置」面板）里。那个窗口是**全局单例**，
  参数管道被多个 mod 猴补丁；「Cargo & Passenger Station Range」(mod.io 6415575)
  会把 `definition.params` **整表替换**、并往实体 `desc.params` 追加参数
  ⇒ `hasEntityParams()` 恒真 ⇒ 面板变成「有标题、正文空白」。
  现在：
    · 定义**零参数** ⇒ 我们完全不参与那条管道，谁去改都伤不到我们；
    · 类型/轨道/站台 三个选项改由**我们自己的独立窗口**呈现
      （gui/construction/tools/bg_editor_window.script.lua）；
    · 选择状态放 **bg_state.lua**（与窗口脚本共享同一个实例）；
    · 动作 recipe 外面再包一层 wrapper recipe，只为拿到
      `customAction.recipe{ isActive = ... }` 这个"本工具是否手持"的信号，
      用来驱动窗口的自动显隐（原版行为由 CallOriginalRecipe 原样保留）。

------------------------------------------------------------------------------]]

local construction_react_util = ug_require "::/gui/construction/construction_react_util.tl"

-- ===== 载入本 mod 的纯逻辑模块（多种加载方式都试一遍，任一成功即可） =========
local ops, mathutil, state, react, copy2

local function tryLoad(paths)
	for _, p in ipairs(paths) do
		local ok, m = pcall(function() return require(p) end)
		if ok and type(m) == "table" then return m end
		local ok2, m2 = pcall(function() return ug_require(p) end)
		if ok2 and type(m2) == "table" then return m2 end
	end
	return nil
end

ops = tryLoad({
	"/bg_editor/bg_ops.lua",
	"advanced_station_editor::/bg_editor/bg_ops.lua",
})
mathutil = tryLoad({
	"/bg_editor/bg_math.lua",
	"advanced_station_editor::/bg_editor/bg_math.lua",
})
-- 共享状态：窗口脚本也 ug_require 同一个路径 ⇒ base/init.lua 的 _ug_loadedModules
-- 按"解析后的绝对路径"缓存 ⇒ 两边拿到的是**同一张表**。
state = tryLoad({
	"advanced_station_editor::/bg_editor/bg_state.lua",
	"/bg_editor/bg_state.lua",
})
-- react 只在"包 wrapper recipe"时用得上；拿不到就退化成原样（两个工具仍可用，
-- 只是没有独立窗口，选项走 bg_state 的默认值）。
react = tryLoad({ "::/gui/main/react.lua" })

-- ★ rev 88：「车站复制工具（第二种）」的共享载荷仓库。
--   ⚠️ 必须**绝对路径优先**，且与 `bg_copy2_menu.script.lua` 用**同一个路径**——
--     两个脚本是引擎的两条不同装载入口，只有 `ug_require` 的路径缓存键相同，
--     才会拿到**同一张表**（同 `bg_state.lua` 的做法，见其顶部注释）。
copy2 = tryLoad({
	"advanced_station_editor::/bg_editor/bg_copy2.lua",
	"/bg_editor/bg_copy2.lua",
})

if ops == nil then
	debugPrint("[ASE] 致命：无法载入 bg_ops.lua，工具不可用")
end
if state == nil then
	debugPrint("[ASE] 致命：无法载入 bg_state.lua，选项不可用")
end
-- ★ rev 88：第二种复制工具专用的载荷仓库。缺了它**只影响这一个工具**（点下去不会注册副本），
--   其余六个工具照常 ⇒ 这里只警告，不阻断。
if copy2 == nil then
	debugPrint("[ASE] 警告：无法载入 bg_editor/bg_copy2.lua ⇒ 「车站复制（第二种）」不可用（其余工具不受影响）")
end


-- ===== 选项数据与选择状态 → bg_state.lua（路线 B） ==========================
--
-- 下拉框的候选列表（轨道 / 站台）、它们的本地化名、重名消歧、以及"当前选中哪一条"，
-- 原先都在本文件里。现在整段搬到 `bg_editor/bg_state.lua`，理由只有一条：
--   **选择值必须被窗口脚本写、被本脚本的动作 recipe 读** ⇒ 需要一个两边都看得到的
--   落脚点。`base/init.lua:60-96` 的 `_ug_loadedModules` 按**解析后的绝对路径**
--   缓存模块 ⇒ 两处 ug_require 同一路径只会实例化一次 ⇒ 天然共享，不需要全局变量。
--   顺带把"重名消歧"这段最怕算错的纯逻辑集中到一处，好在离线单测里钉死。
--
-- ★★ 显示名策略（2026-10-11 用户需求："显示的应该跟随游戏语言"）★
--   显示的**不是**资源技术短名（`simple` / `platform_cargo_era_a`，玩家看不懂），
--   而是资源自己的本地化显示名（`description.name`，引擎已按当前语言解析好）：
--     `standard` → 「标准铁轨」/「Standard Tracks」
--     `platform_passenger_era_b` → 「客运平台」（重名时补年代区间）
--   回落链：bg_ops.assetName() → bg_ops.trackLabel()/listPlatforms().label
--          → 技术短名兜底。全部在 bg_ops 侧 pcall，拿不到就回落 ⇒
--          不会因为"某个第三方 mod 的资产格式不同"而崩或空白。
--   ⚠️ 重名消歧是**必须**的：原版站台按类型命名，`platform_passenger_era_a/b/c`
--      三条的 `description.name` **一模一样**（都叫「客运平台」），只差可用年代
--      （0–1950 / 1950–1990 / 1990–0）⇒ 直接显示会出现三条玩家无法区分的项。
--      做法 = 同一个下拉里重名的项补年代后缀：
--        zh「客运平台（1950 – 1990）」   en「Passenger Platform (1950 – 1990)」
--      年代拿不到就回落技术短名；三段式保证**永不出现两条完全同名**。
--      年代的写法沿用原版 base.mo 里已有的 `{from} – {to}`（U+2013 EN DASH +
--      两侧空格，各语言字体都有该字形，不会变豆腐块 —— 对比当年全角"｜"踩过的坑）；
--      括号形态跟随语言（mod 自己的串 `ase_era_suffix`），不硬编码全角。

--- 惰性枚举资源。列表已就绪时零开销（窗口每帧渲染也安全）；
--   工具每次重建定义时 force 一次，保持"菜单重建即刷新"的旧行为。
local function ensureAssets()
	if state == nil then return end
	local ok, err = pcall(state.ensureAssets, true)
	if not ok then debugPrint("[ASE] 素材枚举异常（已吞）: " .. tostring(err)) end
end

--- 当前选择 → 工具动作需要的 opt 表（判定逻辑是 bg_state.resolve 的纯函数）。
--   顺带做一次**惰性**枚举（已就绪时零开销）：窗口没被打开过时，
--   onHover / onSelect 也要能拿到候选列表。
local function currentOpts()
	if state == nil then return { side = "right" } end
	pcall(state.ensureAssets)
	-- ★ rev 96：雨棚候选也要就绪 —— 否则窗口还没渲染过的那一帧里
	--   `resolve()` 会读到空的 roofIdx（= 无雨棚），悬浮预览与点击结果不一致。
	if state.ensureRoofs ~= nil then pcall(state.ensureRoofs) end
	local ok, opt = pcall(state.resolve)
	if ok and type(opt) == "table" then return opt end
	debugPrint("[ASE] 选项解析异常（已吞）: " .. tostring(opt))
	return { side = "right" }
end

-- ===== 目标列定位（鼠标世界坐标 → 第几列 i） =================================
--
-- v0.5.0 的实现在这里全军覆没，原因有两条，都绕开了：
--   1) 原来把 conComp.transf 当"纯 Lua 表"求逆 —— 它是 **Mat4f userdata**，
--      bg_math.invert 一看到 type ~= "table" 就返回 nil ⇒ 永远定位失败。
--   2) 即使能求逆，行/列主序的假设也容易错。
-- 现在改成：拿光标世界坐标，找**离它最近的槽位**，再用 slot.id 解码出 i
-- （世界坐标由引擎的 Mat4f.transformPosition 算，不做任何存储序假设）。
-- ===== 光标世界坐标（三种工具共用） ==========================================
--   返回 (wx, wy, wz, why)：拿不到时 wx == nil 且 why 说明原因（日志用）。
--   ★ rev 86 抽出来：车站复制工具要拿它当**放置点**，宽度上限修改与插入/替换
--     只用来定位列 —— 三处共用一份，免得"某处忘了包 pcall"再踩一次。
local function cursorWorld()
	local wx, wy, wz, why = nil, nil, nil, nil
	local okPos = pcall(function()
		if api.gui == nil or api.gui.mouse == nil then why = "no api.gui.mouse" return end
		if not api.gui.mouse.hasTerrainPosition() then why = "hasTerrainPosition=false" return end
		local v = api.gui.mouse.getTerrainPosition()
		if v == nil then why = "getTerrainPosition=nil" return end
		wx, wy, wz = ops.v3(v)
	end)
	if not okPos then why = "mouse api error" end
	return wx, wy, wz, why
end

local function locateColumn(con)
	local conComp = api.engine.getComponent(con, api.type.ComponentType.CONSTRUCTION)
	if conComp == nil then
		ops.log("locateColumn: 拿不到 CONSTRUCTION 组件")
		return nil
	end

	local wx, wy, why = cursorWorld()
	if wx == nil then
		ops.logOnce("no-cursor", "locateColumn 失败：拿不到光标世界坐标（" .. tostring(why) .. "）")
		return nil
	end

	-- 2) 最近的槽位 → i
	local i, j, slotId, dist2 = ops.pickColumn(conComp, wx, wy)
	if i == nil then
		ops.logOnce("no-slot", string.format("locateColumn 失败：没有可用的槽位（光标 %.1f, %.1f，槽位数 %d）",
			wx, wy, (conComp.slots and #conComp.slots) or 0))
		return nil
	end
	-- ★ rev 69：文案里**不能放光标坐标与距离** —— 鼠标每帧都在动 ⇒ `logOnce` 的
	--   "文案比较"永远判新 ⇒ 变相变成每帧一条。实测（rev 68 日志）这一条就是
	--   "上 1 秒丢弃 88 条日志"的元凶，把令牌桶吃光后**连 `onSelect` 都被丢了**。
	ops.logOnce("col-" .. tostring(i), string.format("locateColumn: i=%d j=%d slotId=%d", i, j, slotId))
	return i, j
end

--- ★★ rev 86：单模块替换的定位 —— 精确到**格子**（i, j），不是"列"。
--
-- 为什么不能用 locateColumn：槽位是"该格或相邻格有模块"才生成的 ⇒ 有**空槽位**，
-- 且站房槽位的 id 解不出 i ⇒ "最近槽位"经常不是"光标下真实存在的那个模块"。
-- `bg_ops.pickModule` 直接在 `params.modules` 的键里取最近（判据见其注释）。
local function locateModule(con)
	local conComp = api.engine.getComponent(con, api.type.ComponentType.CONSTRUCTION)
	if conComp == nil then
		ops.log("locateModule: 拿不到 CONSTRUCTION 组件")
		return nil
	end
	local wx, wy, why = cursorWorld()
	if wx == nil then
		ops.logOnce("no-cursor", "locateModule 失败：拿不到光标世界坐标（" .. tostring(why) .. "）")
		return nil
	end
	if ops.pickModule == nil then return nil end
	local i, j, slotId, kind = ops.pickModule(conComp, wx, wy)
	if i == nil then return nil end
	ops.logOnce("mod-" .. tostring(i) .. "-" .. tostring(j),
		string.format("locateModule: i=%d j=%d slotId=%s kind=%s", i, j, tostring(slotId), tostring(kind)))
	return i, j
end

-- ===== 提示文案 ==============================================================

local function tooltip(message, state)
	-- ★ 三态取证（construction_react_util.tl makeStyle）：
	--   good=true → "success"（绿）；bad=true → "error-tape"（红）；
	--   两个都不设 → "information"（黄/普通）。此前传 good=false 两头不沾 ⇒ 永远黄色。
	local m = { message = message }
	if state == "good" then m.good = true elseif state == "bad" then m.bad = true end
	return {
		recipe = construction_react_util.SimpleTooltipRecipe,
		param = { message = m },
	}
end

-- ===== 生成 Recipe 的工厂 ====================================================

-- ===== 实体解析（直接解析失败时按光标位置兜底） ==============================
--  实测（2026-10-08）：悬浮 i=0 站台/站房时，引擎递来的实体解析不出 construction
--  （提示停在"请指向模块化车站的某一列"）⇒ 用光标世界坐标反查最近的可编辑车站。
--  ⚠ con 是实体 id（数字），不是组件表 —— 别在工具脚本里直接索引它（v0.20.0 教训）。
local function resolveStation(entity)
	local con = ops.toConstructionEntity(entity)
	if con ~= nil and ops.isEditableStation(con) then return con end
	return nil
end

--- ★ 点击回执通道（rev 69）：**优先走不受令牌桶限流的 `bg_ops.logAlways`**。
--   为什么要有单独一条通道：玩家点一下世界就是一次真正的编辑动作，它的日志
--   绝不能被"悬浮刷屏"挤掉（rev 68 的日志里 `onSelect: replace` 一条都没有，
--   导致"替换落点在 i+2 新增"完全无从取证）。
--   拿不到 `logAlways`（理论上只在"加载了旧版 bg_ops 缓存"时才可能）⇒ 退回普通 log，
--   绝不因为版本错配而丢掉回执。
local function receipt(key, ...)
	if ops == nil then return end
	if ops.logAlways ~= nil then
		local ok = pcall(ops.logAlways, key, ...)
		if ok then return end
	end
	if ops.log ~= nil then pcall(ops.log, ...) end
end

--- 声明"本工具正在被使用"。三个世界侧回调（filter / onHover / onSelect）都调它 ——
--- 它们**只可能由当前选中的那个工具触发**（依据见 filter 里的注释），
--- 所以这是区分各个工具最可靠的信号，窗口标题就靠它（需求 4）。
--- ★ 必须 pcall：filter 每帧每实体都调，一次异常会变成刷屏。
--- ★ rev 86：从 makeRecipe 内部**提到文件级** —— 车站复制 / 宽度上限修改两条 recipe
---   不经过 makeRecipe，但同样需要这条证据（否则它们切进来时窗口不会收）。
local function noteInUse(tool)
	if state == nil then return end
	-- ★ 世界心跳（rev 70）：filter 每帧每实体被调，只被"当前生效工具"触发。
	--   盖时间戳（只写字段，绝不 touch）⇒ 窗口插件据此发现"工具已被换下"
	--   （切分页时引擎侧其它信号全瞎，这是唯一的活信号，见 bg_state 的长注释）。
	if state.noteWorldTick ~= nil then pcall(state.noteWorldTick) end
	if state.noteToolInUse == nil then return end
	local ok, err = pcall(state.noteToolInUse, tool)
	if not ok then debugPrint("[ASE] noteToolInUse 异常（已吞）: " .. tostring(err)) end
end

local function makeRecipe(recipeName, mode, toolOpt)
	local opt = toolOpt or {}
	--- ★ rev 86（单模块替换）：定位到**格子**而不是列；悬浮提示**不要 head**。
	local pickByModule = (opt.pick == "module")
	local noHead = (opt.noHead == true)

	--- 按本 recipe 的定位方式取目标：返回 i, j（模块模式）或 i, j（列模式，j 仅诊断用）
	local function locateTarget(con)
		if pickByModule then return locateModule(con) end
		return locateColumn(con)
	end

	return construction_react_util.RegisterCustomSelectorBasedActionRecipe(recipeName, {		isAvailable = function(_p) return true end,
		filter = function(entity)
			-- ★★ 世界侧证据（2026-10-12）★★
			--   `builtin.Selector` 只在该工具的动作被引擎推上工具栈时才存在
			--   （construction.tl:4708-4714：`bindActionFn` 里只有
			--    `refActiveDefinition == def` 才 `propagateActionFn`）
			--   ⇒ `filter` 被调用 = "本工具就是当前被选中的那个"。
			--   ⚠️ 不能用 `params.isActive`：鼠标模式下它对**每个**条目都是 true
			--      （construction.tl:313 初始值就是 `not isGamepadInputMode()`，
			--       而复位点 `abortAction` 在 `not gamepadMode` 时直接 return）
			--      ⇒ 两个工具同时为 true，区分不出来。详见 bg_state.activeTool 的长注释。
			noteInUse(mode)
			if ops == nil then return false end
			return resolveStation(entity) ~= nil
		end,
		onHover = function(p, entity)
			noteInUse(mode)
			if ops == nil then return { param = tooltip(_("ase_err_no_ops")) } end
			-- ★ 整段包一层保护：悬浮是**每帧**调用的，任何没捕获的异常都会变成
			--   "每帧一条 Lua error"（2026-10-08 实测：describe 的 format 踩 nil ⇒ 刷 219 条）。
			--   这里出错只降级成一条普通提示，绝不刷屏。
			local okH, res = pcall(function()
				local con = resolveStation(entity)
				if con == nil then
					return { param = tooltip(_("ase_hint_pick_station")) }
				end
				local i, j = locateTarget(con)
				if i == nil then
					return { param = tooltip(_("ase_hint_no_column")) }
				end
				-- ★ 列高亮（用户需求）：在悬浮的那一列上方生成一个临时 HUD 图标。
				--   实现见 bg_ops.markColumn（内部限流 + pcall；不可用时只记一行日志）。
				--   ★ mode 必须传：插入 = 标"该列右边缘"（新列插进去的临界线）；
				--     替换 = 标"该列几何中心"（跨格货运站台 ⇒ 落在两格之间的那条线）；
				--     单模块替换 = 标"悬浮模块自己那一格"（rev 86，落点跟行走）。
				if ops.markColumn ~= nil then ops.markColumn(con, i, j, mode) end
				-- 更新"连续悬浮"状态：检测鼠标是否离开过当前列 ⇒ 离开过就清掉红色标记
				if ops.noteHover ~= nil then ops.noteHover(con, i) end
				-- 选择值来自 bg_state（我们自己的独立窗口在写），**不再**读原版参数面板。
				local opt2 = currentOpts()
				opt2.atI = i
				opt2.atJ = j
				opt2.dryRun = true          -- 悬浮每帧都跑，只做布局规划
				local plan = ops.plan(con, mode, opt2)

				-- ★★ C-a 类（v0.46.0）：**上一次点击被引擎拒绝过**（且还悬浮在同一列）。
				--   用户定稿：这一类**整体替换**提示内容（不再拼 head/describe），
				--   文案 = `ase_warn_engine_reject`（两行：先说原因，再说怎么办）。
				--   ⚠️ 判据是"引擎拒绝过"这件事本身，**不是**匹配引擎返回的文本 ——
				--     引擎给的是已本地化的一句话，且没有"撞建筑/撞道路"这种细分说法
				--     （见 docs/引擎拒绝原因-调研.md）。我们自己的内核已经把
				--     "宽度/重叠/数据契约"三类提前拦成红色提示了 ⇒ 能走到引擎拒绝这一步的，
				--     基本就是"与建筑/道路/外部轨道连接冲突"。
				--   ⚠️ 引擎原文**仍然写日志**（下面那行 logOnce），只是不再塞进提示框。
				local rr = (ops.rejectReason ~= nil) and ops.rejectReason(plan.conEntity, i) or nil
				if rr ~= nil then
					ops.logOnce("reject-" .. tostring(con) .. "-" .. tostring(i) .. "-" .. tostring(rr),
						"引擎拒绝（C-a）：原因原文=" ..
						((type(rr) == "string" and rr ~= "") and rr or "（未能读出，见 apply 的日志）"))
					return { param = tooltip(_("ase_warn_engine_reject"), "bad") }
				end

			-- ★★ rev 86（单模块替换）：用户要求「鼠标悬浮提示文案：head 去掉即可，
			--   其他与替换工具保持一致」⇒ 本分支**不拼 head**，只给 describe。
			local text, st
			if noHead then
				st = plan.ok and "good" or "bad"
				text = ops.describe(plan)
			else
				-- B 类：head + describe（+ 不可行原因）
				--   head（v0.46.0）：由内部的 i 换算成面向玩家的"第 N 列"（基准 = 车站最左占用列）。
				--   原来这里是 `i=%d｜本列：trackx4`（暴露内部列号与族名代号）⇒ 用户要求改掉。
				local prof = ops.inspectColumn(ops.getParams(con), i)
				local head = ops.columnLabel(i, prof and prof.iMin)
				st = plan.ok and "good" or "bad"
				-- ★ 分隔符用**半角分号 + 空格**（v0.48.0）：原先用全角"｜"，
				--   英文字体（Lato）没有这个字形 ⇒ 显示成豆腐块（用户实测截图）。
				--   半角分号三语字形都有，且与 describe 内部的"；"（站房拆除句，各语言自己写）不冲突。
				text = head .. "; " .. ops.describe(plan)
			end
			-- ★★ rev 69 新增：**模式自检**（"替换落点跑到 i+2 新增"的排查抓手）★★
			--   正常时 `plan.report.action` 必然 == 本 recipe 的 mode
			--   （`bg_ops.plan` 里 mode 唯一决定走 planInsert / planReplace）。
			--   一旦不等，就说明"这条 recipe 的 mode 与它算出来的动作不一致" ——
			--   悬浮提示本身就会写错（替换工具却显示"新增…"），必须留痕。
			if plan.ok and plan.report ~= nil and plan.report.action ~= nil
				and plan.report.action ~= mode then
				receipt("mode-mismatch-hover-" .. tostring(mode) .. "-" .. tostring(plan.report.action),
					string.format("★模式不一致（悬浮）: recipe=%s mode=%s 但 report.action=%s atI=%s",
						tostring(recipeName), tostring(mode), tostring(plan.report.action),
						tostring(plan.report.atI)))
			end
			-- 诊断（logOnce，按 车站/列/状态 去重）：确认"提示已产出"。
			--   ★ rev 69：`文案` 里含 `第 N 列`，它随悬浮列变化 ⇒ 列号已在**键**里，
			--     所以这里不会刷屏（同一列文案稳定）。仍保留 state 便于看颜色变化。
			ops.logOnce("hover-" .. tostring(con) .. "-" .. tostring(i) .. "-" .. tostring(st),
				"onHover 产出提示: state=" .. tostring(st) .. " 文案=" .. text)
			return { param = tooltip(text, st) }
		end)
			if okH and type(res) == "table" then return res end
			if ops.logOnce ~= nil then
				ops.logOnce("hover-err", "onHover 内部异常（已吞掉，避免每帧刷日志）: " .. tostring(res))
			end
			return { param = tooltip(_("ase_hint_pick_station")) }
		end,
		onSelect = function(p, entity)
			noteInUse(mode)
			if ops == nil then return end
			local con = resolveStation(entity)
			if con == nil then
				receipt("sel-nostation", "★点击回执: recipe=" .. tostring(recipeName) ..
					" mode=" .. tostring(mode) .. "，但解析不出可编辑车站 ⇒ 未执行")
				return
			end
			local i, j = locateTarget(con)
			if i == nil then
				receipt("sel-nocol",
					"★点击回执: recipe=" .. tostring(recipeName) .. " mode=" .. tostring(mode) ..
					"，但定位不到目标（鼠标不在车站上？）⇒ 未执行")
				return
			end
			local opt2 = currentOpts()
			opt2.atI = i
			opt2.atJ = j
			opt2.rawEntity = entity       -- 事后校验要用它反查重建后的建筑实体
			local plan = ops.plan(con, mode, opt2)
			if not plan.ok then
				receipt("sel-fail-" .. tostring(mode) .. "-" .. tostring(plan.reason),
					"★点击回执: recipe=" .. tostring(recipeName) .. " mode=" .. tostring(mode) ..
					" 定位 i=" .. tostring(i) .. " j=" .. tostring(j) ..
					" ⇒ 规划失败: " .. tostring(plan.reason))
				return
			end
			-- ★★ rev 69 新增：**点击回执**（走"重要通道"，不受令牌桶限流）★★
			--   为什么必须：rev 68 的日志里**一条 `onSelect: replace` 都没有** ——
			--   悬浮日志把每秒 20 条的额度吃光了，最关键的证据全被丢弃。
			--   回执里同时打 `mode` / `定位 i` / `report.action` / `report.atI`，
			--   这样"替换工具却在 i+2 新增"这类问题**一眼可判**：
			--     · 若是 `report.action=insert` ⇒ mode（或 recipe 身份）错了；
			--     · 若是 `report.action=replace` 而 `atI` 不对 ⇒ 定位/吸附错了。
			local r = plan.report or {}
			receipt("sel-ok-" .. tostring(mode) .. "-" .. tostring(i) .. "-" .. tostring(j) ..
				"-" .. tostring(r.action),
				string.format("★点击回执: recipe=%s mode=%s 定位 i=%d j=%s ⇒ action=%s 实际落点 atI=%s atJ=%s 请求 i=%s 旧跨格=%s ⇒ %s",
					tostring(recipeName), tostring(mode), i, tostring(j),
					tostring(r.action), tostring(r.atI), tostring(r.atJ), tostring(r.requestedI),
					tostring(r.oldSpan), tostring(ops.describe(plan))))
			-- ★★ 硬校验：`bg_ops.plan` 里 mode 唯一决定走 planInsert / planReplace
			--   ⇒ `report.action` 必须等于本 recipe 的 mode。不等就**拒绝执行**
			--   （宁可这一次点击无效，也绝不写入一个玩家没预期的布局）。
			if r.action ~= nil and r.action ~= mode then
				receipt("mode-mismatch-" .. tostring(mode) .. "-" .. tostring(r.action),
					"★★ 模式不一致：recipe=" .. tostring(recipeName) .. " 的 mode=" .. tostring(mode) ..
					"，但规划结果是 " .. tostring(r.action) .. " ⇒ **已中止本次操作**（避免写入错误布局）")
				return
			end
			ops.apply(plan, function(success, rolledBack)
				if rolledBack then
					ops.log("!! 这次操作顶到了车站宽度上限，引擎会丢掉最外侧一列 —— 已自动还原")
				end
			end)
		end,
	})
end

local RawInsertRecipe = makeRecipe("AseInsertColumnAction", "insert")
local RawReplaceRecipe = makeRecipe("AseReplaceColumnAction", "replace")
-- ★ rev 75：移除工具（第三个条目）。makeRecipe 完全参数化（filter/onHover/onSelect
--   里的 mode 只是透传给 bg_ops.plan / markColumn / describe）⇒ "remove" 零新分支。
local RawRemoveRecipe = makeRecipe("AseRemoveColumnAction", "remove")
-- ★ rev 86：单模块替换（第四个条目）。与整列替换共用同一套通道，只有两处不同：
--   ① 定位到**格子**（`bg_ops.pickModule`，见 locateModule）；
--   ② 悬浮提示**不要 head**（用户需求「鼠标悬浮提示文案：head 去掉即可，
--      其他与替换工具保持一致」）。
local RawModuleRecipe = makeRecipe("AseModuleReplaceAction", "module",
	{ pick = "module", noHead = true })

--- 带格式参数的取串（三语）：`_()` 取到就用 `string.format` 填参，失败退回原文。
--   为什么要它：宽度上限的悬浮文案要带两个数字（用户给的原文里就是 `{x}` / `{y}`）。
local function trf(key, ...)
	local s = _(key)
	if type(s) ~= "string" or s == "" then return key end
	if select("#", ...) == 0 then return s end
	local ok, out = pcall(string.format, s, ...)
	if ok and type(out) == "string" then return out end
	return s
end

-- ★★ 车站复制工具 —— 用户需求 2 ★★
--   （rev 88 引入时叫「车站复制（第二种）」；★ rev 90 起是**唯一**的车站复制工具 ——
--     rev 86 的第一种（SimpleProposal 自研放置路径）已按用户 2026-10-15 实测对比拍板删除，
--     历史机制对比见 rev 89 前的版本留档 / 交接文档。）
--
-- 机制（详见 bg_editor/bg_copy2.lua 顶部）：把车站变成**建筑页里的一张卡片**，
--   然后交给**原版建造 GUI** 手持与放置
--   （用户原话：「对该火车站进行手持和放置，与正常放置建筑流程一致」）。
--
-- 交互：**对车站点一次** = 保存 ⇒ 自动跳到建筑页并选中那张副本卡片 ⇒ 玩家直接放。
--   （保存的机制链：载体 metacon + createTemplateFn + 猴补丁建造菜单，
--     见 bg_copy2_carrier.* / bg_copy2_menu.*。身份证级别的取证写在 bg_copy2.lua 顶部。）
--
-- 设置窗口：**无**（用户需求里没提参数）。
--- 「车站复制（第二种）」的点击处理本体（rev 89 从 `onSelect` 里提出来）。
--
-- 为什么提出来：它**必须能被 pcall 包住**（理由见下面 onSelect 的注释），
--   而 `pcall(function() … end)` 会把整段逻辑多缩进一层、可读性明显变差；
--   提成文件级 local 函数之后，`onSelect` 只剩一行 pcall + 一行失败回执。
--
-- ⚠️ **本函数的入参是实体 id，不是组件表**（`resolveStation` = `toConstructionEntity`
--   的返回值，见本文件 227 行那条 v0.20.0 教训）：
--     · 能直接喂给 `ops.captureStation` / `ops.stationDisplayName` / `ops.markColumn`
--       —— 它们内部自己 `getComponent`；
--     · 想读 `fileName` 这类**组件字段**必须再要一次组件（`ops.conOf`）。
--   2026-10-15 用户报的「使用复制工具（第二种）时报错」就是漏了这一步：
--   写成 `srcRes = con.fileName` ⇒ `attempt to index local 'con' (a number value)`。
local function copy2SelectStation(entity)
	local con = resolveStation(entity)
	if con == nil then
		receipt("copy2-nostation", "★点击回执: 车站复制(第二种) —— 解析不出车站 ⇒ 未执行")
		return
	end
	if copy2 == nil then
		receipt("copy2-nolib",
			"★点击回执: 车站复制(第二种) —— 共享模块 bg_copy2.lua 未载入 ⇒ 无法注册副本")
		return
	end

	-- ① 采集（ops.captureStation：fileName + params(native 全量) + transf）
	local okCap, capReason = ops.captureStation(con)
	if not okCap then
		receipt("copy2-cap-" .. tostring(capReason),
			"★点击回执: 车站复制(第二种) —— 采集车站失败: " .. tostring(capReason))
		return
	end
	-- ② 翻译成建造模板（引擎 createTemplateFn 的格式）
	local tpl, tplErr, tplInfo = ops.buildCopyTemplate()
	-- ⚠️ 采完就**清掉**剪贴板（captureStation 会把"手持车站"写进去；本工具的载荷走
	--    建筑页卡片，不消费剪贴板 ⇒ 不清掉会残留一次过期状态，污染下一次采集）。
	ops.clearClip()
	if tpl == nil then
		receipt("copy2-tpl-" .. tostring(tplErr),
			"★点击回执: 车站复制(第二种) —— 建造模板生成失败: " .. tostring(tplErr))
		return
	end

	-- ③ 卡片名：★ 用户 2026-10-15 拍板——**固定**为「已保存的车站」。
	--    不再用"车站名 +（副本）"后缀、也不再追加序号（多座副本靠缩略图区分）；
	--    键已不带 %d ⇒ trf 无参直取，不能再用 trf 的填参功能。
	local cardName = trf("ase_copy2_card_name")

	-- ④ 组件表：**只为读 `fileName` 用**。`con` 是实体 id，直接索引它就是上面那条崩溃。
	--   `ops.conOf` 四种入参通吃（见 bg_ops.conOf 的长注释）⇒ 拿不到就写 nil，不影响保存。
	local conComp = (ops.conOf ~= nil) and ops.conOf(con) or nil

	-- ⑤ 发布载荷 → 请求建造菜单把这张卡片替玩家点中
	local payload = copy2.publish(tpl, {
		name = cardName,
		description = _("ase_copy2_card_desc"),
		constructionFileName = tpl.constructions[1].constructionFileName,
		srcRes = (conComp ~= nil) and conComp.fileName or nil,
	})
	copy2.requestSelect(payload.resName)

	receipt("copy2-ok-" .. tostring(payload.id),
		string.format("★点击回执: 车站复制(第二种) —— 已保存副本 #%d（%s，模块 %s 条）⇒ 请求建筑页选中 %s",
			payload.id, tostring(payload.name),
			tostring(tplInfo and tplInfo.moduleCount),
			tostring(payload.resName)))
	if tplInfo ~= nil and tplInfo.variantNonZero > 0 then
		-- 模板里的模块值只能是"纯资源名"（不带 variant）⇒ 有非 0 变体时要说清楚
		receipt("copy2-variant",
			string.format("!! 车站复制(第二种)：有 %d 个模块的 variant ≠ 0，副本会退回默认变体（请把这条发我）",
				tplInfo.variantNonZero))
	end
end

local RawCopy2Recipe = construction_react_util.RegisterCustomSelectorBasedActionRecipe(
	"AseCopy2StationAction", {
		isAvailable = function(_p) return true end,
		filter = function(entity)
			noteInUse("copy2")
			if ops == nil then return false end
			-- 只认车站：第一步必须"选中一座车站"才有东西可保存。
			return resolveStation(entity) ~= nil
		end,
		onHover = function(p, entity)
			noteInUse("copy2")
			if ops == nil then return { param = tooltip(_("ase_err_no_ops")) } end
			local okH, res = pcall(function()
				local con = resolveStation(entity)
				if con == nil then
					return { param = tooltip(_("ase_hint_copy_station")) }
				end
				-- 整站图钉（与第一种、宽度上限工具一致）
				if ops.markColumn ~= nil then ops.markColumn(con, 0, nil, "station") end
				-- 已经注册过一份 ⇒ 提示"会替换掉那一份"（否则玩家会以为能囤很多份）
				local have = (copy2 ~= nil and copy2.get() ~= nil)
				return { param = tooltip(_(have and "ase_hint_copy2_replace" or "ase_hint_copy2_it"), "good") }
			end)
			if okH and type(res) == "table" then return res end
			if ops.logOnce ~= nil then
				ops.logOnce("copy2-hover-err", "车站复制(第二种) onHover 内部异常（已吞）: " .. tostring(res))
			end
			return { param = tooltip(_("ase_hint_copy_station")) }
		end,
		onSelect = function(p, entity)
			noteInUse("copy2")
			if ops == nil then return end
			-- ★★ rev 89：整段包一层 pcall（与 onHover 对齐）★★
			--   2026-10-15 用户实测（截图 Clipboard_Screenshot-3）：本体里曾写 `con.fileName`，
			--   而 `con` 是 `resolveStation` 递来的**实体 id**（不是组件表 —— 见本文件
			--   227 行那条 v0.20.0 教训）⇒ 抛 "attempt to index local 'con' (a number value)"
			--   ⇒ **整个点击处理被中断**，玩家只看到一条 Lua error、什么也没发生。
			--   onHover 一直有这层保护（出错只降级成一条提示），onSelect 却裸奔 ⇒ 补上：
			--   今后任何一处内部异常都变成**一条点击回执**（可取证），绝不再弹错误框。
			local okS, errS = pcall(copy2SelectStation, entity)
			if not okS then
				receipt("copy2-select-err",
					"★点击回执: 车站复制(第二种) —— 点击处理内部异常（已拦住，未写入任何东西）: " .. tostring(errS))
			end
		end,
	})

-- ===== ★★ rev 86：宽度上限修改工具（用户需求 3）★★ ===========================
--
-- 交互：对车站点击一次 ⇒ 把车站资源换成 mod 内置的宽版车站（`bg_ops.planWiden`），
--   `params.aseForwardDist` 由设置窗口的滑动条决定（宽度 - 10）。
-- 限制（用户需求 4）：参数宽度 < 当前车站宽度 ⇒ **阻止 + 红色提示 + 失败音效**。
-- 悬浮文案（用户需求 5）：未选中 = 「请向鼠标移动至需要扩宽的车站」；
--   悬浮 = 「当前车站宽度上限为{x}，点击后将宽度上限修改为{y}格」。
local RawWidenRecipe = construction_react_util.RegisterCustomSelectorBasedActionRecipe(
	"AseWidenStationAction", {
		isAvailable = function(_p) return true end,
		filter = function(entity)
			noteInUse("widen")
			if ops == nil then return false end
			return resolveStation(entity) ~= nil
		end,
		onHover = function(p, entity)
			noteInUse("widen")
			if ops == nil then return { param = tooltip(_("ase_err_no_ops")) } end
			local okH, res = pcall(function()
				local con = resolveStation(entity)
				if con == nil then
					return { param = tooltip(_("ase_hint_widen_station")) }
				end
				-- 整站图钉（同车站复制工具：用户需求「图标悬浮位置，同车站复制工具」）
				if ops.markColumn ~= nil then ops.markColumn(con, 0, nil, "station") end

				local target = nil
				if state ~= nil and state.widenWidth ~= nil then target = state.widenWidth end
				if target == nil then target = 40 end
				-- ★ rev 87：`stationWidthLimit` 现在返回 (宽度, 是否确证)。
				--   旧实现拿实例槽位范围反推 ⇒ 3 条轨的车站读数 13（用户实测反馈）。
				local cur, exact = nil, false
				if ops.stationWidthLimit ~= nil then
					cur, exact = ops.stationWidthLimit(con)
				end

				if cur ~= nil and exact and cur == target then
					-- 已经是这个宽度 ⇒ 点了也是白点（中性提示，不是错误）
					return { param = tooltip(trf("ase_hint_widen_already", cur)) }
				end
				local chk = ops.widenCheck(con, target)
				if not chk.ok then
					-- 用户指定的红色文案（原文照抄）
					return { param = tooltip(_("ase_widen_refuse"), "bad") }
				end
				-- ★ rev 99：`exact == false` 时读数只是**下界**（槽位范围推出来的），
				--   不能写成"上限为 N"（用户 2026-11-07 实测：bigger_stations 车站
				--   显示 19、加几列后变 27）。这种情况改用"至少 N 格"的文案。
				if exact then
					return { param = tooltip(trf("ase_hint_widen_it", cur or target, target), "good") }
				end
				return { param = tooltip(trf("ase_hint_widen_it_unknown", cur or target, target), "good") }
			end)
			if okH and type(res) == "table" then return res end
			if ops.logOnce ~= nil then
				ops.logOnce("widen-hover-err", "宽度上限修改 onHover 内部异常（已吞）: " .. tostring(res))
			end
			return { param = tooltip(_("ase_hint_widen_station")) }
		end,
		onSelect = function(p, entity)
			noteInUse("widen")
			if ops == nil then return end
			local con = resolveStation(entity)
			if con == nil then
				receipt("widen-nostation", "★点击回执: 宽度上限修改 —— 解析不出可编辑车站 ⇒ 未执行")
				return
			end
			local target = nil
			if state ~= nil and state.widenWidth ~= nil then target = state.widenWidth end
			if target == nil then target = 40 end
			-- ★ rev 87：已经就是这个宽度 ⇒ 不做无意义的全量重建（直接给回执）。
			local cur, exact = nil, false
			if ops.stationWidthLimit ~= nil then
				local okC, c0, e0 = pcall(ops.stationWidthLimit, con)
				if okC then cur, exact = c0, e0 == true end
			end
			if cur ~= nil and exact and cur == target then
				receipt("widen-noop-" .. tostring(target),
					"★点击回执: 宽度上限修改 —— 当前上限已经是 " .. tostring(target) .. " 格，无需替换")
				return
			end
			local plan = ops.planWiden(con, target, { rawEntity = entity })
			if not plan.ok then
				receipt("widen-fail-" .. tostring(plan.reason),
					"★点击回执: 宽度上限修改 ⇒ 失败: " .. tostring(plan.reason) ..
					"（当前上限=" .. tostring(plan.currentWidth) ..
					" 已用列=" .. tostring(plan.used) .. " 目标=" .. tostring(target) .. "）")
				-- ★ 用户需求 4：阻止时**触发音效**，方法与资源与插入/替换被引擎拒绝一致。
				ops.playBuildSfx(false, "widen")
				return
			end
			receipt("widen-ok-" .. tostring(target),
				string.format("★点击回执: 宽度上限修改 ⇒ 旧上限=%s%s 已用列=%s 目标=%s（forwardDist=%s）资源=%s→%s",
					tostring(plan.report.currentWidth),
					(plan.report.currentExact == false) and "（推测值）" or "",
					tostring(plan.report.used),
					tostring(target), tostring(target - 10),
					tostring(plan.report.oldRes), tostring(plan.report.res)))
			ops.apply(plan, function(success, rolledBack)
				if rolledBack then
					ops.log("!! 宽度上限修改后被引擎判定越界 —— 已自动还原")
				end
			end)
		end,
	})


-- ===== ★★ 世界动作挂载探针（2026-10-12 rev 67）★★ ============================
--
-- 玩家报的三个现象：
--   · 「有时候打开插入工具，是替换的设置窗口；替换工具是插入的设置窗口」；
--   · 「切换分页不会关闭设置窗口，甚至退出车站配置也不会关闭设置面板」；
--   · 「打开插入之后，设置窗口闪一下就消失了」。
--
-- 前五版的判据全部作废，逐条实测留证（详见 bg_state.lua 顶部那段长注释）：
--   · `params.isActive` —— 鼠标模式下对**每个**条目恒为 true
--     （`construction.tl:313` 初值 = `not isGamepadInputMode()`，唯一复位点
--       `abortAction` 在非手柄时直接 return）；
--   · 世界侧回调（filter / onHover / onSelect）—— 两个工具同时被调，
--     日志里"世界侧证据"隔帧交替，判不出是哪一个；
--   · **帧计数 / 时间窗口** —— 前提就是错的：React GUI **不按帧渲染**，
--     实测日志里帧计数**停在 1/1 一动不动**，而时间窗口是 0.15 秒
--     ⇒ 一秒里 85% 的时间被判"已卸载" ⇒ **窗口闪一下就消失**（就是这一轮的现象）；
--   · `debug.getupvalue` 借引擎闭包（rev 66）—— 实测日志
--     `[ASE] 窗口探针：装入失败（no-debug-lib）`：**mod 沙盒里没有 `debug` 库**。
--
-- ★ 正解 = 在"世界动作 fn"的**挂载 / 卸载**这两个事件上做文章（与帧率彻底无关）：
--   引擎把"当前生效动作"挂上工具栈时，只有 `refActiveDefinition == def` 的会走到
--   `propagateActionFn`（`construction.tl:4710-4714`）—— 这正是引擎自己的
--   `isActionActive` 语义（`:759`）；而 `useAction` 在动作变化时先 `unbindAction`
--   （`react.lua:599-609`），且建造工具在工具栈里**只有一个 entry**
--   （`construction.tl:4868` push 一次）⇒ **任一时刻至多一个工具的动作挂着**，
--   切换时旧动作**必然 unmount**、新动作**必然 mount**。
--
--   那个动作 fn（`construction_react_util.tl:1356` 的 `actionFn`）是基础 recipe 用
--   **`params.setActionFn(actionFn, key2)`**（`:1434`）交出去的 —— 而这份 `params`
--   正是我们转交给原版 recipe 的那个表 ⇒ **包一层就能收到这两个事件**。
--   实现见下面的 `wrapActionFn` / `withWrappedSetActionFn`。
--
--   ★ 另外保留一道既不依赖 debug、也不依赖事件的闸门：分页 tab 的可见性
--     （`api.gui.byId.isVisible(tabId .. ".tab")`，见 `installPageProbe`）——
--     每帧可查、便宜，专治"切分页 / 退出车站配置"时窗口该收未收。

--- ★ 我们分页的 tab 节点 id（**不依赖 debug 库**的推断值）★★
--   引擎自己就是拿它判"本分页还开着吗"的（`construction.tl:431`）：
--       if not api.gui.byId.isVisible(params.tabId .. ".tab") then abort() end
--   推断依据（全部在 gui/construction/construction.tl）：
--     `:4009` menuId = "menu.construction." .. string.lower(menu)
--     `:4028` tabId  = menuId .. "." .. category.category
--     `:4091` 我们的分页挂在 addCategoryNew("MODULES", …)
--     我们的定义 menuCategory.categories[1].category = "modules_editor"
--     `:2927` tab 节点 id = tabId .. ".tab"
--   ⚠️ 猜错**不会**导致"窗口打不开"：bg_state.runPageProbe 有"没见过它为真就绝不判假"
--      的闸门（猜错 = 没有这道闸门的行为，代价为 0；猜对 = 白赚一个可靠判据）。
--   ★★ 2026-10-12 rev 67 已实测坐实这个 id 是对的：我们自己的分页资源文件是
--      `content/gui/construction/menu/modules_categories/bg_editor.res.lua`
--      （`menu = "MODULES"`、`category = "modules_editor"`）⇒ 与推断链完全一致。
local DEFAULT_TAB_ID = "menu.construction.modules.modules_editor"

--- ★★ rev 69：分页探针改成**多候选 id** ★★
--
--   原版 `ConstructionCategory` 里给子页节点挂 id 的代码是**两路**
--   （`construction.tl:2890-2927`）：
--     · 单定义子页 ⇒ `ConstructionSublistSingle{ meta = { id = sublistData.tabId } }`
--     · 多定义子页 ⇒ `ConstructionSublist{ meta = { id = sublistData.tabId .. ".tab" } }`
--   （`sublistData.single = (data.getDefinitions == nil)`，`construction.tl:2604`）
--   ⇒ 只赌其中一个后缀，一旦猜错就**恒为 false**，而"没见过真就绝不判假"的闸门
--     会让它**彻底失效**（返回 nil，等于没装）。所以这里把两个候选都查一遍。
--   ⚠️ 但**判定语义必须保持"或"**：只要有任意一个候选可见，就说明本页还在显示。
local TAB_ID_SUFFIXES = { ".tab", "" }

--- 单节点的可见性三读（rev 70）。
--   rev 69 实测：切分页时 `isVisible` 仍为 true（C++ TabWidget 用"暂停子树"
--   而非 setVisible），所以再补两个角度：
--     · isVisibleRecursive —— 父链上任一不可见 ⇒ false（只要 TabWidget 藏的是
--       某个中间容器，这条就能命中）；
--     · getSize —— 暂停的子树若被逐出布局，尺寸可能归零（Vec2f，尽力而为）。
--   返回 (true/false/nil, 命中说明)；nil = 三个读数都给不出结论。
local function probeNodeVisible(nodeId)
	local vis, rec = nil, nil
	local w, h, gotSize = nil, nil, false
	pcall(function() vis = api.gui.byId.isVisible(nodeId) end)
	pcall(function() rec = api.gui.byId.isVisibleRecursive(nodeId) end)
	pcall(function()
		local r1, r2 = api.gui.byId.getSize(nodeId)
		if type(r1) == "number" and type(r2) == "number" then
			w, h, gotSize = r1, r2, true
		elseif type(r1) == "table" or (r1 ~= nil and type(r1) == "userdata") then
			-- Vec2f 可能以表/用户数据形态出现：尽力读 x/y 字段
			local okx, x = pcall(function() return r1.x end)
			local oky, y = pcall(function() return r1.y end)
			if okx and oky and type(x) == "number" and type(y) == "number" then
				w, h, gotSize = x, y, true
			end
		end
	end)
	if rec == false then return false, "递归可见=false" end
	if vis == false then return false, "可见=false" end
	if gotSize and (w <= 0 or h <= 0) then
		return false, string.format("尺寸=%s x %s", tostring(w), tostring(h))
	end
	if vis == true or rec == true then return true, nil end
	return nil, nil
end

--- 装入"分页可见性"探针（**永远装得上**，不需要 debug 库）。
local function installPageProbe(tabId)
	if state == nil or state.setPageProbe == nil then return end
	local id = (type(tabId) == "string" and tabId ~= "") and tabId or DEFAULT_TAB_ID
	local ids = {}
	for _, suffix in ipairs(TAB_ID_SUFFIXES) do ids[#ids + 1] = id .. suffix end
	-- 诊断：第一次读到真 / 第一次读到假时各记一条 —— 日志里能看出节点 id 形态
	--   以及"切分页时到底是哪个读数变了"。
	local hitLogged = false
	local missLogged = false
	state.setPageProbe(function()
		local any = nil
		local why = nil
		for _, nodeId in ipairs(ids) do
			local vis, reason = probeNodeVisible(nodeId)
			if vis == true then
				any = true
				if not hitLogged then
					hitLogged = true
					debugPrint("[ASE] 分页闸门：可见节点 = " .. nodeId ..
						"（另一个候选 " .. id .. TAB_ID_SUFFIXES[1] .. " 不必再看）")
				end
				break
			end
			if vis == false then
				any = false
				why = nodeId .. "：" .. tostring(reason)
			end
		end
		if any == false and not missLogged then
			missLogged = true
			debugPrint("[ASE] 分页闸门：判假依据 = " .. tostring(why))
		end
		return any
	end)
end

--- ★★ 装入"建造菜单当前在哪一页"探针（闸门 ②，rev 69 新增）★★
--
--   原版 `construction.ConstructionTool` 的 `getActiveVariant` 直接返回 `toolParam.tabKey`
--   （`construction.tl:5083-5084`），而 `tabKey = categories[targetIndex].id`，`id` 就是
--   `addCategoryNew` 里的 `string.lower(menu)` ⇒ MODULES 页 = `"modules"`。
--   ⇒ `getDefaultToolStackApi().getActiveTool()` 的第二个返回值 = 当前建造页 id。
--
--   ★ 只采信两种情况：
--     · `variant == 我们这页` ⇒ true；
--     · `variant` 是**别的已知建造页** ⇒ false（确定不在我们这页）。
--   其它情况（栈顶不是建造工具 / 读不到 / 出现未知 variant）一律 nil ⇒ 不影响判定。
local OUR_MENU_VARIANT = "modules"
local OTHER_MENU_VARIANTS = {
	road = true, rail = true, water = true, air = true,
	landscaping = true, town = true, industry = true, bulldozer = true,
}
local function installStackProbe()
	if state == nil or state.setStackProbe == nil then return end
	local globals = nil
	pcall(function() globals = ug_require "::/gui/main/game_react_globals.tl" end)
	if globals == nil or globals.getDefaultToolStackApi == nil then
		debugPrint("[ASE] 分页闸门②：拿不到 game_react_globals.getDefaultToolStackApi，跳过")
		return
	end
	local loggedVariant = nil
	state.setStackProbe(function()
		local api_ = nil
		pcall(function() api_ = globals.getDefaultToolStackApi() end)
		if api_ == nil or api_.getActiveTool == nil then return nil end
		local toolDef, variant = nil, nil
		if not pcall(function() toolDef, variant = api_.getActiveTool() end) then return nil end
		if toolDef == nil or variant == nil then return nil end
		if variant ~= loggedVariant then
			loggedVariant = variant
			debugPrint("[ASE] 分页闸门②：建造工具当前页 = " .. tostring(variant))
		end
		if variant == OUR_MENU_VARIANT then return true end
		if OTHER_MENU_VARIANTS[variant] == true then return false end
		return nil
	end)
end

--- ★★ 装入"子页被暂停"探针（闸门 ③，rev 69 新增）★★
--
--   `builtin.TabWidgetChild`（`gui/main/builtin.lua:303-324`）把两个子节点的暂停模式
--   交给 C++ 的 BuiltinTabWidget 改写；非活动子页的整棵子树因此是"暂停"的，
--   而 `react.onPausedChange` 就是这个状态变化的官方回调（`react.lua:571-573`）。
--   我们内部任意一层（wrapper recipe）注册它，就能拿到"本页被暂停/恢复"。
local function installPauseProbe()
	if react == nil or react.onPausedChange == nil then return end
	if state == nil or state.notePaused == nil then return end
	pcall(react.onPausedChange, function(paused)
		pcall(state.notePaused, paused)
	end)
end

--- 装入"与 recipe 实例无关"的两个探针（只装一次即可 —— 它们只读 api / 全局表，
--- 不依赖任何 recipe 上下文，所以新实例不会把它们弄死）。
local ctxFreeProbesInstalled = false
local function ensureCtxFreeProbes()
	if ctxFreeProbesInstalled then return end
	ctxFreeProbesInstalled = true
	installPageProbe(nil)
	installStackProbe()
end

-- ===== 世界动作 fn 的挂载 / 卸载 → bg_state.actionHeld ========================
--
--   ★ 为什么可以"包"：基础 recipe 里只有一句
--       params.setActionFn(actionFn, recipeName .. tostring(params.definition))
--     （`construction_react_util.tl:1434`），而 `params.setActionFn` 是引擎在
--     `ConstructionDefinitionItem` 里现造的闭包（`construction.tl:415-418`）——
--     我们手里拿到的就是它 ⇒ 把 `params` 浅拷一份、只换掉这个字段再交给原版 recipe，
--     就能在"我们的动作被挂上工具栈"的那一刻收到通知。
--
--   ★ 为什么在包里注册 `react.onMount` / `onUnmount` 是安全的：那个包会在
--     **动作 recipe 自己的上下文**里被调用 —— 引擎自己的 `actionFn` 同样在里面调
--     `react.useState` / `onMount` / `onUnmount`（`construction_react_util.tl:1356-1368`）
--     ⇒ 事件随组件实例精确触发；引擎切换动作时会 `discardNodeIdentity`
--     （`builtin.lua:1172-1174`）⇒ 旧实例**必然**卸载 ⇒ 我们必然收到 `onUnmount`。
--
--   ★ 包装按"原始 fn"缓存（弱键表）⇒ 同一个 fn 不会每次都被包出一个新函数，
--     免得工具栈因为"fn 变了"而白白把动作重挂一次。

--- 世界动作 fn 的包装缓存（弱键，键 = 原始 actionFn）。
local actionWrapCache = setmetatable({}, { __mode = "k" })

--- 诊断去重（每槽一条）：只在挂载事件第一次真的到达时打一行。
-- ★ rev 79：三槽齐（少了 remove 会让 `mountLogged[slot]` 恒为 nil ⇒ 每次挂载都刷日志）。
local mountLogged = { insert = false, replace = false, remove = false }

--- 把动作 fn 包一层：**被引擎渲染 = 本槽就是当前生效工具**；被卸载 = 不再是。
---   拿不到 react 时原样返回（那时只剩分页闸门，窗口仍能开关，只是收敛慢一点）。
local function wrapActionFn(fn, slot)
	if type(fn) ~= "function" then return fn end
	local cached = actionWrapCache[fn]
	if cached ~= nil then return cached end
	local wrapped = function(...)
		if state ~= nil and state.noteActionMount ~= nil then
			local okM, errM = pcall(state.noteActionMount, slot)
			if okM then
				if not mountLogged[slot] then
					mountLogged[slot] = true
					debugPrint("[ASE] 窗口：世界动作挂载事件已接上（" .. tostring(slot) ..
						"）—— 手持工具判定改用事件驱动")
				end
			else
				debugPrint("[ASE] 窗口：noteActionMount 异常（已吞）: " .. tostring(errM))
			end
			-- ★ 每个动作实例只注册一次卸载回调：`useRef` 按**实例**存储（react.lua:484-487），
			--   重渲染不会重复注册；引擎切换动作会丢弃节点身份 ⇒ 新实例会重新注册。
			if react ~= nil and react.useRef ~= nil and react.onUnmount ~= nil then
				local okR, doneRef = pcall(react.useRef, false)
				if okR and doneRef ~= nil then
					local okG, done = pcall(function() return doneRef:get() end)
					if okG and done ~= true then
						pcall(function() doneRef:set(true) end)
						local okU = pcall(react.onUnmount, function()
							if state ~= nil and state.noteActionUnmount ~= nil then
								pcall(state.noteActionUnmount, slot)
							end
						end)
						if not okU then
							debugPrint("[ASE] 窗口：onUnmount 注册失败（已吞）—— " ..
								"松开工具后靠分页闸门收窗口")
						end
					end
				end
			end
		end
		return fn(...)
	end
	actionWrapCache[fn] = wrapped
	return wrapped
end

--- 浅拷贝 `params` 并只换掉 `setActionFn` —— 原版 recipe 完全按老样子工作，
--- 只是它交出去的"世界动作 fn"被我们包了一层（见上）。
local function withWrappedSetActionFn(params, slot)
	if type(params) ~= "table" then return params end
	local orig = params.setActionFn
	if type(orig) ~= "function" then return params end
	local copy = {}
	for k, v in pairs(params) do copy[k] = v end
	copy.setActionFn = function(fn, key2)
		local ok, res = pcall(orig, wrapActionFn(fn, slot), key2)
		if not ok then
			debugPrint("[ASE] 窗口：setActionFn 转发失败（已吞）: " .. tostring(res))
		end
		return res
	end
	return copy
end

-- ===== 动作 recipe 外面再包一层（只为拿到"本工具是否手持"） ==================
--
-- 原版渲染菜单条目时是这样调用动作 recipe 的（gui/construction/construction.tl:409-419）：
--     customAction.recipe{
--         gameCtx = …, definition = …, customParam = …,
--         isActive = actionPresentState:old(),      -- ⚠️ 鼠标模式下**恒为 true**，别用它判手持
--         abort = …, setActionFn = …, getCurrentParams = …,
--     }
-- 所以只要把定义里的 `recipe` 换成**我们自己的 wrapper recipe**，就能白拿这份 params，
-- 而原版行为（悬浮 / 选择 / IA_APPLY / 焦点限制）由 `CallOriginalRecipe` 原样保留 ——
-- 这是官方 recipe replacement 机制，`blueprint_demo` 的 menu_refresh.script.lua:41/91
-- 就是这么把整个建造窗口包起来的。
--
-- ★★ 关键点：我们可以**改这份 params 再交出去** —— 这正是"世界动作挂载探针"
--    （②）的实现方式（见上面的 `withWrappedSetActionFn`）。
--
-- 这一层现在做三件事：
--   ① **渲染心跳**（`state.noteToolAlive(slot)`，帧计数 +1）—— 只服务**兜底路径**。
--      ⚠️ rev 66 删掉了原先额外注册的 `react.onStep` 心跳：引擎**没有注销接口**，
--         注册即永生 ⇒ 条目卸载后计数照样涨 ⇒ 判定恒真 ⇒ 窗口永不关。
--      ⚠️ rev 67 进一步查明：连"渲染心跳"本身也**不能当存活证据**
--         （React GUI 不按帧渲染，实测帧计数停在 1/1）⇒ 已降级为最后兜底。
--   ② **世界动作挂载探针（主判据）** —— 把 `params.setActionFn` 包一层，
--      收"我们的动作挂上 / 摘下工具栈"这两个事件。见 `withWrappedSetActionFn`。
--   ③ **分页闸门（辅助，不依赖 debug）** —— 见 `ensureCtxFreeProbes` /
--      `installPauseProbe`（rev 69 起是**三条**独立闸门：tab 节点可见性、工具栈当前页、
--      子页被暂停）。

--- 每个条目实例只注册一次"暂停探针"（`onPausedChange` 挂在**本实例**上）。
local function installPauseProbeOnce()
	if react == nil or react.onPausedChange == nil then return end
	if react.useRef == nil then return end
	local okR, doneRef = pcall(react.useRef, false)
	if not okR or doneRef == nil then return end
	local okG, done = pcall(function() return doneRef:get() end)
	if not okG or done == true then return end
	pcall(function() doneRef:set(true) end)
	installPauseProbe()
end

--- 诊断去重（每槽一条）：证明"这条 recipe 真的被渲染过" —— 打印**注册名**，
---   这样"替换工具跑的是插入的 recipe"这类问题在日志里一眼可见。
---   ★ rev 86 从 3→6，★ rev 88 再 +copy2 ⇒ 7 个；★ rev 90 删第一种复制（copy）⇒ 6 个。
local renderLogged = {}
for _, s in ipairs((state ~= nil and state.toolSlots) or { "insert", "replace", "remove", "module", "widen", "copy2" }) do
	renderLogged[s] = false
end

local function wrapForWindow(name, raw, slot)
	if react == nil or react.RegisterWrapperRecipe == nil or state == nil then
		debugPrint("[ASE] 独立窗口包装不可用（react / state 缺失），工具仍可用，只是不弹窗口")
		return raw
	end
	local ok, wrapped = pcall(react.RegisterWrapperRecipe, name, raw, function(params)
		state.ui[slot] = (type(params) == "table" and params.isActive == true)
		-- ① 渲染心跳（**只在这里记**；不要再挂 onStep，理由见上）
		if state.noteToolAlive ~= nil then state.noteToolAlive(slot) end
		-- ③ 分页闸门 ① + ②（与 recipe 上下文无关 ⇒ 全局只装一次）
		ensureCtxFreeProbes()
		-- ③ 分页闸门 ③：暂停探针挂在**本实例**上 ⇒ 每个实例都要注册（旧实例随节点销毁）
		installPauseProbeOnce()
		-- ④ 首次渲染日志（证明 recipe 身份）
		if not renderLogged[slot] then
			renderLogged[slot] = true
			debugPrint("[ASE] 工具 recipe 渲染: slot=" .. tostring(slot) ..
				" recipeName=" .. tostring(name))
		end
		-- ② 把交出去的世界动作 fn 包一层（挂载/卸载事件）+ 原版行为
		return react.CallOriginalRecipe(raw, withWrappedSetActionFn(params, slot))
	end)
	if ok and type(wrapped) == "function" then return wrapped end
	debugPrint("[ASE] 独立窗口包装失败（已吞）: " .. tostring(wrapped) .. " —— 回退为不包装")
	return raw
end

local InsertRecipe = wrapForWindow("AseInsertColumnActionUI", RawInsertRecipe, "insert")
local ReplaceRecipe = wrapForWindow("AseReplaceColumnActionUI", RawReplaceRecipe, "replace")

-- ★★ rev 79：移除工具**也要包窗口包装**（rev 75~78 是裸 recipe，这是 bug）★★
--   为什么必须包（用户实测"切到移除工具，参数窗口还是不关"）：
--     `wrapForWindow` 里做了两件窗口判定必需的事 ——
--       ① `state.noteToolAlive(slot)`（回落路径的帧心跳）；
--       ② `withWrappedSetActionFn`：把交出去的"世界动作 fn"包一层，于是
--          `bg_state.actionHeld.remove` 才会有挂载/卸载记录。
--     移除工具不包 ⇒ 它挂上工具栈时 `actionHeld` **一个字都不写**；
--     而切工具时**上一条工具的 unmount 事件又不可靠**（实测日志里出现过
--     "切到移除后仍打印 `动作挂载 false/true`"= replace 还挂着）
--     ⇒ `bg_state.activeTool()` 一直返回上一个工具 ⇒ 窗口不收、标题也错。
--   ⇒ 包上之后三槽齐活：任一时刻至多一个为真，切换即换人。
--
--   ⚠️ "移除没有参数 ⇒ 不弹参数窗口"这件事**不靠"不包装"实现**，
--      而是靠窗口插件里的 `wantTool`（只有 insert/replace 才 want）
--      + 世界侧证据闸门（见 bg_editor_window.script.lua 的 ④ 段）。
local RemoveRecipe = wrapForWindow("AseRemoveColumnActionUI", RawRemoveRecipe, "remove")

-- ★★ rev 86：三个新工具**同样必须包窗口包装**（同上面移除工具的理由，一字不差）★★
--   · 单模块替换有参数窗口 ⇒ 必须包；
--   · **车站复制 / 宽度上限修改没有参数窗口**，但它们切上工具栈时同样要把
--     `state.actionHeld.<slot>` 写上、把世界心跳打起来 ——
--     否则从「插入」切过去时上一条工具的 unmount 事件可能没送到
--     ⇒ `bg_state.activeTool()` 一直返回 "insert" ⇒ **参数窗口关不掉、标题也错**
--       （rev 79 在移除工具上实测过这条，代价是一次返工）。
--   ⇒ 六槽一律包，一个不落。守卫：tools/check_tool_mode.py。
local ModuleRecipe = wrapForWindow("AseModuleReplaceActionUI", RawModuleRecipe, "module")
local WidenRecipe  = wrapForWindow("AseWidenStationActionUI", RawWidenRecipe, "widen")
-- ★★ rev 88：车站复制（第二种）—— 七槽同样要包（同上理由，一个字不差）★★
--   它**没有参数窗口**，但切上工具栈时必须把 `state.actionHeld.copy2` 写上、世界心跳打起来，
--   否则从上一条工具切过来时 `bg_state.activeTool()` 会滞留旧值 ⇒ 参数窗口关不掉、标题也错。
local Copy2Recipe  = wrapForWindow("AseCopy2StationActionUI", RawCopy2Recipe, "copy2")

-- ===== 定义工厂 ==============================================================

-- 工具槽 → 图标文件短名。★ rev 86：六个工具**各有一套素材**
--   （生成器 tools/make_tool_icons.py；规格与原版 gui/construction/tools/*.tga 一致）。
--   · module = 复用替换图标 + 下方文字「替换（单模块）」（用户需求 6）
--   · widen = 占位图（用户需求「图标待定」，后续可换）
--   ★ rev 90：第一种复制（copy 槽）已删；其图标文件 tool_copy_*.tga **保留** ——
--     copy2 仍在复用它（见下）。
local ICON_KIND = {
	insert = "insert", replace = "replace", remove = "remove",
	module = "module", widen = "widen",
	-- ★ rev 88：车站复制（第二种）**复用 copy 的图标文件**（用户"图标待定"）。
	--   注意：这里填的是**图标文件短名**，不是槽位名 ⇒ 不能写 "copy2"
	--   （否则会去找不存在的 tool_copy2_en.tga ⇒ 贴图找不到且不报错）。
	copy2 = "copy",
}

-- 图标（v0.50.0）：**按游戏语言选图标卡**（120×150 透明底，与原版
--   `gui/construction/tools/*.tga` 同规格；替代原先借用的 symbol_wrench 小方块）。
--   · 语言 API：`app.getUserProfile():getLanguage().code`（type.d.tl:3441，原版大量使用）
--     ⇒ zh_CN / zh_TW → 中文卡，**其余语言一律回落英文卡**（默认图）。
--   · 全程 pcall：离线单测 / 引擎异常时也回落英文卡；两类卡都随 mod 发布 ⇒ 回落路径必存在
--     （规避"贴图找不到且不报错"的老坑）。
--   · 引用写**基础名**（不带 @2x），引擎自动挑 @2x 版本。
local function toolIcon(mode)
	local code = ""
	pcall(function() code = app.getUserProfile():getLanguage().code or "" end)
	local lang = (code == "zh_CN" or code == "zh_TW") and "zh" or "en"
	local kind = ICON_KIND[mode] or "insert"
	return "advanced_station_editor::/gui/construction/tools/tool_" .. kind .. "_" .. lang .. ".tga"
end

-- ★★ 关键：`moduleType` 决定这个定义在 MODULES 菜单里**是否被保留**。
--   见 gui/construction/construction.tl 里 addCategoryNew("MODULES", …) 的过滤：
--       local moduleType = definition.moduleType
--       if moduleTypes[moduleType] == nil or not moduleTypes[moduleType].available then
--           return          -- 直接丢弃
--       end
--   `moduleTypes` 由 api.engine.util.construction.getSlotTypes(实体) 与
--   constructionComp.slotConfig 的键组成，取值就是车站槽位类型名：
--       "track" / "passenger_platform" / "cargo_platform" /
--       "passenger_platform_roof" / "cargo_platform_roof" /
--       "passenger_platform_addon" / "cargo_platform_addon" …
--   （原版模块是用 ModuleDesc.type 填这个字段的。）
--   不填 ⇒ moduleType 为 nil ⇒ 定义被丢弃 ⇒ 分页里 0 个条目 ⇒ **整页不显示**。
--   "track" 是任何模块化车站必然存在的槽位类型，所以两个工具都用它。
local MODULE_TYPE = "track"

--- 诊断去重（每个 mode 一条）：证明每份定义各自拿到的是**哪条 recipe**。
--   ★ rev 69 新增的用意（本轮"替换落点跑到 i+2 新增"的排查）：如果两个定义都拿到
--     插入 recipe，行为就是"替换工具在 i+2 新增一列"—— 这条日志一眼可判。
--- ★ rev 86/88：槽位扩到七个 ⇒ 这里也按 state.toolSlots 建表。
--   ★ rev 90：删第一种复制（copy 槽）⇒ 回落列表同步去掉 copy。
-- ⚠️ 这两处是**回落**列表（state 缺失时用），必须与 bg_state.TOOL_SLOTS 同步。
local defLogged = {}
for _, s in ipairs((state ~= nil and state.toolSlots) or { "insert", "replace", "remove", "module", "widen", "copy2" }) do
	defLogged[s] = false
end

-- 工具槽 → 定义元数据（名称/描述键 + 菜单排序）。
--   ★ rev 86：六个工具**统一在这张表里**，makeDefinition 里不再散落 if-else
--     （rev 79/rev 85 两次返工都是因为"新加的槽漏了某个三元表达式"）。
--   order 的间隔留够，方便以后在中间插新工具：
--     1000 插入 / 2000 替换 / 2500 替换（单模块）/ 3000 移除 / 4500 车站复制(copy2) / 5000 宽度上限修改
--     （rev 90 删第一种 copy 后，其原占的 4000 空缺保留，便于以后插新工具）
local DEF_SPEC = {
	insert  = { name = "ase_tool_insert_name",  desc = "ase_tool_insert_desc",  order = 1000 },
	replace = { name = "ase_tool_replace_name", desc = "ase_tool_replace_desc", order = 2000 },
	module  = { name = "ase_tool_module_name",  desc = "ase_tool_module_desc",  order = 2500 },
	remove  = { name = "ase_tool_remove_name",  desc = "ase_tool_remove_desc",  order = 3000 },
	widen   = { name = "ase_tool_widen_name",   desc = "ase_tool_widen_desc",   order = 5000 },
	-- ★ rev 88 引入（当时是第七个条目）；★ rev 90 起是唯一车站复制工具（copy 槽已删）。
	--   载荷走"建筑页卡片 + 原版手持/放置"。order 沿用 4500（copy 原占的 4000 已空缺）。
	copy2   = { name = "ase_tool_copy2_name",   desc = "ase_tool_copy2_desc",   order = 4500 },
}

-- 工具槽 → { recipe, recipe 注册名 }（自检日志要用注册名）。
local function recipeFor(mode)
	if mode == "insert" then return InsertRecipe, "AseInsertColumnActionUI" end
	if mode == "replace" then return ReplaceRecipe, "AseReplaceColumnActionUI" end
	if mode == "module" then return ModuleRecipe, "AseModuleReplaceActionUI" end
	if mode == "remove" then return RemoveRecipe, "AseRemoveColumnActionUI" end
	if mode == "widen" then return WidenRecipe, "AseWidenStationActionUI" end
	if mode == "copy2" then return Copy2Recipe, "AseCopy2StationActionUI" end
	return nil, "未知"
end

local function makeDefinition(constructionDefinition, mode)
	local spec = DEF_SPEC[mode]
	if spec == nil then
		debugPrint("★★ [ASE] 致命：未知的工具槽 mode=" .. tostring(mode) .. " ⇒ 定义无法创建")
		return nil
	end
	local recipe, recipeName = recipeFor(mode)
	-- ★ rev 69 自检 ①：定义 ↔ recipe 的绑定关系（每个 mode 只记一次）。
	if not defLogged[mode] then
		defLogged[mode] = true
		debugPrint("[ASE] 工具定义已创建: mode=" .. tostring(mode) .. "，recipe=" .. tostring(recipeName))
	end
	-- ★ rev 69 自检 ②：**硬校验**绑定是否正确。写错即等于"替换工具执行插入逻辑"
	--   （症状 = 点货运站台第二格时在 i+2 新增一列、货运站台不动）。
	--   ★ rev 86：判据改成"表驱动"（recipeFor 是唯一真值）⇒ 不可能再出现
	--     "新加的槽忘了加进校验三元表达式"这种事。
	if recipe == nil then
		debugPrint("★★ [ASE] 致命：工具槽 mode=" .. tostring(mode) ..
			" 拿不到 recipe —— 工具行为会错乱，请把这条日志发我")
	end
	-- v0.52.0（用户定稿）：选中工具时的大图 = 车站截图**原样**（720×405），
	--   不加图标/文字/任何内容，**所有工具共用一张**，无语言变体。
	local preview = "advanced_station_editor::/gui/construction/tools/tool_preview.tga"
	-- 重建菜单时刷一次候选资源（等同旧 refreshAssetLists 的时机），
	-- 之后独立窗口与 onHover 直接读 bg_state 里已有的列表。
	ensureAssets()
	local ret = {
		resName = constructionDefinition,
		icon = { icon = toolIcon(mode), lockedIcon = toolIcon(mode) },
		previewIcon = { icon = preview },
		name = _(spec.name),
		description = _(spec.desc),
		action = "ACTION_CUSTOM",
		availability = { yearFrom = 0, yearTo = 0 },
		-- ★★ 路线 B：参数面板清空 —— 但**必须写成空表 `{}`，绝不能省掉这个键** ★★
		--   1) 三个选项（类型 / 轨道 / 站台）已搬到独立窗口
		--      （gui/construction/tools/bg_editor_window.script.lua）⇒
		--      本定义对原版参数管道的贡献 = 0 ⇒ range mod 那三处猴补丁伤不到我们。
		--   2) ⚠️⚠️ **`params` 这个键本身不能删**（2026-10-12 实测踩坑，代价=游戏左键全废）：
		--      原版 gui/construction/construction.tl 有多处**不加保护**地访问它 ——
		--        :1980                          `index > #definition.params`
		--        :4611 / :4630 / :4737          `for __, param in ipairs(activeDefinition.params)`
		--        :1520 / :1563 / :1615 / :1630 / :1645 / :1986 / :2002
		--                                       `definition.params[...]`
		--      ⇒ `params == nil` 时这些行直接抛 Lua error（`#nil` / `ipairs(nil)`），
		--        而它们恰好跑在"本定义成为当前建造定义"那一步
		--        （`updateCurrentParamsInApi` / `getAllParams`）⇒ 工具状态更新中断、
		--        动作 recipe 拿不到 setActionFn ⇒ **左键点世界毫无反应**（选不中、放不下），
		--        远比"面板空白"严重。日志里甚至连 Lua error 都不一定留痕。
		--      ⇒ 原版零参数工具同样写 `params = {}`
		--        （gui/construction/tools/industry_greenify_tool.script.tl:95）。
		--      ⇒ 离线回归：tools/check_tool_defs.py（已挂进 run_tests.sh 第 0c 步）。
		params = {},
		-- 让定义能存活在 MODULES 菜单里（见上面 MODULE_TYPE 的说明）
		moduleType = MODULE_TYPE,
		hudIcons = {
			componentTypes = { api.type.ComponentType.STATION_GROUP },
		},
		customAction = {
			recipe = recipe,
		},
		menuCategory = {
			categories = {
				{ category = "modules_editor", order = spec.order },
			},
		},
	}
	return ret
end

-- ===== 导出 ==================================================================
--
-- ⚠️ 引擎用 loaderHelper:useFn 加载本文件，它**必须先调用 data()** 拿到模块表，
--   再在返回的表里按 `fileName@<名字>` 查函数。少了 data() 会直接报
--   "function data() not defined"（base/init.lua 的 dataNotDefined）。
--   同时文件名末尾再 `return M`，让 require/ug_require 路径也能用。

local M = {}

M.getDefinition_insert = function(constructionDefinition, _repository, _params)
	return makeDefinition(constructionDefinition, "insert")
end

M.getDefinition_replace = function(constructionDefinition, _repository, _params)
	return makeDefinition(constructionDefinition, "replace")
end

-- ★ rev 86：单模块替换（第四个条目）—— 只替换鼠标下**那一格**的模块为另一种模块，
--   格数变化时按用户给的 (a)~(f) 六条规则平移剩余模块（见 bg_layout.planReplaceModule）。
M.getDefinition_module = function(constructionDefinition, _repository, _params)
	return makeDefinition(constructionDefinition, "module")
end

-- ★ 车站复制工具（rev 88 引入为「第二种」；★ rev 90 用户拍板删第一种 copy ⇒ 本函数成为唯一）——
--   点一下**保存**，然后在建筑页（RAIL 分类）注册一张"与所选车站完全一致的火车站"卡片，
--   并自动替玩家选中它 ⇒ 接下来就是**原版建造流程**（手持预览/旋转/碰撞/造价全部白拿）。
--
--   机制 = 引擎自带的 MetaConstruction（载体资源 + createTemplateScript +
--   `constructionTemplate = -1`），把模板塞进 `constructionBuilder`，由原版建造 GUI 接管
--   （见 docs/车站复制与宽度上限-可行性分析.md 第 6.3 节）。
--   被删的第一种走 SimpleProposal 自研放置路径（历史实现见 rev 89 前的版本）。
--   设置窗口：无。图标：暂无专属图标（复用 copy 时代的 tool_copy_*.tga）。
M.getDefinition_copy2 = function(constructionDefinition, _repository, _params)
	return makeDefinition(constructionDefinition, "copy2")
end

-- ★ rev 86：宽度上限修改（第六个条目）—— 把车站资源换成 mod 内置的宽版车站资源，
--   从而把宽度上限从原版 25 格改成设置窗口里那个值（25..99，步长 5，默认 40）。
--   长度上限一字不动（用户需求「车站最大长度不做修改」）。
M.getDefinition_widen = function(constructionDefinition, _repository, _params)
	return makeDefinition(constructionDefinition, "widen")
end

-- ★ rev 75：移除工具 —— 删除选中的整列（含空档隔开的模块、含货运站台跨格），
--   右侧剩余列向左补齐。行为见 bg_ops.plan 的 "remove" 分支与 bg_layout.planRemoveColumn。
M.getDefinition_remove = function(constructionDefinition, _repository, _params)
	return makeDefinition(constructionDefinition, "remove")
end


-- 路线 B 之后这里**没有** params 相关导出：定义不带参数，
-- 参数的显隐（曾经的 checkEnabledFn）随参数一起取消了 ——
-- 三个选项现在由独立窗口承载，窗口里只画当前 kind 对应的那个下拉。

-- loaderHelper:useFn 加载的脚本必须定义 data()
function data()
	return M
end

return M
