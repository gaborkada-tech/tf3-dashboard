-- ============================================================================
--  bg_copy2_carrier.metacon.lua —— 「车站复制工具」的**载体资源**（= 那张常驻卡片）
-- ============================================================================
--
-- 【它是什么】一个 `MetaConstructionDesc`（元建筑）—— 引擎里"可动态决定要建什么"的
--   那一类建筑描述。原版「仓库」就是这条路：
--     base/content/warehouses.zip!warehouses/warehouse_era_a_universal.metacon.tl
--     它的 `createTemplateScript` 由 `bg_copy2_carrier.script.lua` 提供，
--     返回「要建造什么」（建造模板）。
--
-- 【为什么需要它】引擎的建造器（`ConstructionBuilder`）只认**资源名**：
--     constructionBuilder.constructions       = { <资源名> }
--     constructionBuilder.constructionTemplate = -1   （-1 = 问资源自己的 createTemplateScript）
--     constructionBuilder.params               = 会被**原样**交给 createTemplateFn / updateFn
--   ⇒ 想要"让原版建造 GUI 帮我们摆一座任意布局的车站"，就必须有一个**真实存在**的资源
--     去承接这份模板。载体就是这个"接盘资源"。
--   （取证：`gui/construction/construction_react_util.tl:3167-3179` 与
--     `addMetaConstruction` 里 `constructionTemplate = -1` 的赋值。）
--
-- 【2026-10-21 方案 A：载体自己就是那张卡（不再隐藏）】
--   上一代把载体塞进 `modules_editor`（MODULES 分页）并靠 `moduleType` 过滤掉它，
--   然后"复制之后在列表里运行期插一张卡" —— 那条路必须**重建整棵建造窗口**，
--   代价是四轮事故（见 `docs/复制车站-快捷键失效与length报错-根因分析.md`）。
--
--   现在：载体直接放在 `rail_buildings`（原版车站同一个分页，`order = 9000` 排最后）
--   ⇒ 引擎在 `getConstructionDefinitions` 里**原生**就会把它变成一张卡
--   ⇒ 列表内容从头到尾不变 ⇒ 永远不需要重建窗口。
--
--   ⚠️ `menuCategory.categories` **必须只有一条**：
--      `construction_react_util.tl` 的 `getMenuCategories` 里
--        `doCopy = #menuCategory.categories > 1`
--      ⇒ 只有一条时引擎**不拷贝**定义对象，列表里冻的就是这张表本身，
--        我们才能在 `bg_copy2_menu.script.lua` 里**就地改 name/icon** 让卡片立刻变样。
--      （两条以上 ⇒ 引擎 shallowCopy ⇒ 我们改的是副本，卡片永远显示旧名字。）
--
-- 【没有复制载荷时它是什么】`params` 在这里按**原版客运站**逐字声明
--   （tracks / length / trackType / catenary，取自
--     `base/content/stations/rail.zip!rail/modular_station/modular_station.con.lua`
--     的 `makeBaseParams()`），`heightAdjustable = true` 补上高度参数。
--   ⇒ 建造页里这张卡长得、摆起来都跟原版客运站一样（`bg_copy2_menu.script.lua`
--     在没有载荷时直接把建造器指向原版 con），不是一张死卡。
--
-- ⚠️ 这个文件本身**不做任何事** —— 真正产出模板的是同名的 `.script.lua`。
--    少一个都不行（`.res.lua` 那套"三件套"的教训，见 bg_editor_tool.script.lua 顶部）。
-- ⚠️ 图标借用了车站复制工具的**占位图**（用户说图标待定）。换图标只改这两行。
-- ============================================================================

local param_util = require "::/scripts/construction/param_util.tl"

--- 与原版 `modular_station.con` 的 `makeBaseParams()` 逐字相同（只去掉被注释掉的项）。
--   ★ 键名/`values`/`defaultIndex`/`group` 一个都不能改：
--     `construction_react_util.tl:3150` 的 `filterToDefinitionParams` 只让
--     `constructionParam = true` 的键进入 `constructionBuilder.params`，
--     而原版车站脚本读的就是 `params.length`（`modular_station.script.lua:123`
--     的 `lmap[params.length + 1]`）—— 缺一个就抛 nil。
local function makeBaseParams()
	return {
		{
			key = "tracks",
			name = _("Tracks"),
			group = "tracks",
			values = { "1", "2", "3", "4", "5", "6", "7", "8" },
			defaultIndex = 1,
			displayMode = "Horizontal",
		},
		{
			key = "length",
			name = _("Length"),
			group = "tracks",
			values = { "80", "120", "160", "240", "320" },
			defaultIndex = 3,
			displayMode = "Sparse",
			formatValueScript = {
				fileName = "::/scripts/construction/param_util.script@formatLengthValueFn",
				params = {
					values = { 80, 120, 160, 240, 320 },
					forceSmallUnit = true,
				},
			},
		},
		-- 同一个 key 分两段年代声明（原版就是两段：1930-1980 只有简单/标准，
		-- 1980 之后多出高速）—— 引擎按年份挑那一段的 values。
		param_util.makeTrackTypeDefaultParam(),
		param_util.makeTrackTypeHighSpeedParam(),
		param_util.makeTrackCatenaryParam(),
	}
end

function data()
	return {
		-- 常驻：任何时候都可用（复制载荷是**会话内**的事，与年代无关）
		availability = { yearFrom = 0, yearTo = 0 },

		-- 与原版车站同一套放置层（等高线）与 HUD 图标（客运、轨道）
		configureLayerScript = {
			fileName = "::/gui/construction/construction_desc_layers.script@configureDefaultLayerFn",
			params = { heightmapContours = true },
		},
		configureHudIconsScript = {
			fileName = "::/gui/construction/construction_desc_hud_icons.script@configureStationHudIconsFn",
			params = { cargo = false, rail = true },
		},

		description = {
			name = _("ase_copy2_carrier_name"),
			description = _("ase_copy2_carrier_desc"),
			icon = "advanced_station_editor::/gui/construction/tools/tool_copy_en.tga",
			previewIcon = "advanced_station_editor::/gui/construction/tools/tool_preview.tga",
			-- 属性只在"没有载荷"时被看到（复制之后卡片显示的是源车站的属性）。
			-- 数值取原版客运站的量级，第二项 -1 = 无上限（原版 metacon 的写法）。
			attributes = {
				noise = { 25, -1 },
				pollution = { 45, -1 },
				maintenanceCost = { 33000, -1 },
				cost = { 198000, -1 },
			},
		},

		-- ★ 这张卡自己要摆参数面板（键名必须与原版客运站一致，见 makeBaseParams 注释）
		params = makeBaseParams(),
		-- ★ 让 `,`/`.` 高度快捷键有东西可调：
		--   `makeConstructionBuilderParams` 里 `if (not definition or definition.heightAdjustable)`
		--   才 push 那个 key = "height" 的面板项，而快捷键注册（`construction_react_util.tl:3717`）
		--   第一句就是 `if bottomBarApi.getParamByKey("height") == nil then return false end`。
		heightAdjustable = true,

		menuCategory = {
			categories = {
				-- ⚠️ 一条，且只有一条（理由见文件头）
				{ category = "rail_buildings", order = 9000 },
			},
		},
		order = 9000,

		-- 建造音效 / HUD 音效：与原版车站同一套（不写也不报错，但摆车站没声音很怪）
		soundConfig = {
			soundSet = { name = "::/stations/rail/sound/modular_rail_station.snd" },
			effects = {
				select = { "::/stations/rail/sound/selected_passengertrainstation2.wav" },
			},
			builderAudioRes = "::/gui/construction/sound/buildoze_construction_large.builder_audio",
		},

		createTemplateScript = {
			fileName = "advanced_station_editor::/gui/construction/tools/bg_copy2_carrier.script@createTemplateFn",
			params = {},
		},
	}
end
