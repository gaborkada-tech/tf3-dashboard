-- ============================================================================
--  bg_copy2_carrier.script.lua —— 载体的 `createTemplateFn`
-- ============================================================================
--
-- 引擎在建这座"载体建筑"时（预览、造价、碰撞都由它自己算）会调用这里的
-- `createTemplateFn(captureParams, params)`，拿"要建造什么"。
-- 返回值**必须**是 `{ constructions = { { … } } }`：
--   C++ 侧读 `result.constructions`，返回 nil / 少了这个键就当场抛
--   "Value is not a table [key = constructions]"
--   （用户 2026-10-21 报的那条红字，来源 `train_fever/.../util_interface.cpp:2308`）。
--
-- 【载荷从哪来】`params` 就是**建造器的 params**（`ConstructionBuilder.params`），
--   而 `bg_copy2_menu.script.lua` 在建造动作生成时往里面放了
--   `params.aseCopyTemplate`（= `bg_ops.buildCopyTemplate()` 的产物）。
--   ⇒ 本文件**不读任何模块状态、不碰 api**，只做"取出来 + 深拷一份还回去"。
--
--   这一点是刻意的：
--     · `createTemplateFn` 在**内容脚本 VM** 里执行，读不到 GUI VM 的模块
--       （`bg_copy2.lua` 之类）⇒ 任何"共享内存"方案都不可靠；
--     · 引擎可能会**持有并复用**返回的表 ⇒ 必须还一份**深拷贝**，
--       否则我们自己的载荷会被引擎就地改写（原版仓库的 createTemplateFn 也是每次新建表）。
--
-- 【没有载荷时**必须**给一座真车站，绝不能返回 nil】
--   引擎不止"点在卡片上"这一条路会调这里：
--     `construction.tl:3612-3673` 为了给卡片算造价/属性，会用
--     `definition.constructions[1]` + `definition.constructionTemplate` 直接调
--     `api.engine.util.construction.getConstructionResult(...)`，
--     那条路的 params 是全局参数 + 面板当前值，**永远不带** `aseCopyTemplate`。
--   （菜单脚本已把定义的 `constructions` 改成原版 con，正常情况下这条不会再落到我们头上；
--     这里再兜一层，保证任何漏网路径都只表现为"摆出一座普通客运站"，而不是崩界面。）
--
-- ============================================================================

--- 没有载荷时的兜底建造目标：原版模块化车站（客运）。
local DEFAULT_CON = "::/stations/rail/modular_station/modular_station.con"

--- 深拷贝（只处理表/字符串/数字/布尔 —— 载荷里不会有别的东西）。
--   带深度上限：万一载荷被谁接成了环，宁可返回 nil 也不要把主线程转死。
local function deepCopy(v, depth, seen)
	if type(v) ~= "table" then return v end
	depth = depth or 0
	if depth > 24 then return nil end
	seen = seen or {}
	if seen[v] then return nil end
	seen[v] = true
	local r = {}
	for k, c in pairs(v) do
		local cv = deepCopy(c, depth + 1, seen)
		if cv == nil and c ~= nil then return nil end
		r[k] = cv
	end
	seen[v] = nil
	return r
end

--- 只留标量参数（标量 = C++ 那边能直接转换的），并补上 `templateIndex`。
--   原版车站的 createTemplateFn 第一句就拿 `params.templateIndex` 判年代/货客
--   （`modular_station.script.lua:115-116`），缺了它就是 nil 比较 ⇒ 抛错。
local function sanitizeParams(params)
	local out = {}
	if type(params) == "table" then
		for k, v in pairs(params) do
			local tk, tv = type(k), type(v)
			if tk == "string" and (tv == "number" or tv == "string" or tv == "boolean") then
				out[k] = v
			end
		end
	end
	if out.templateIndex == nil then
		local year = tonumber(out.year) or 0
		-- 0/2/4 = 客运**非尽头**站（A/B/C 三个年代），零基下标
		out.templateIndex = (year >= 1990) and 4 or ((year >= 1950) and 2 or 0)
	end
	if out.tracks == nil then out.tracks = 0 end
	if out.length == nil then out.length = 2 end            -- 索引 2 = 160 m
	if out.trackType == nil then out.trackType = 1 end
	if out.catenary == nil then out.catenary = 1 end
	return out
end

--- 兜底模板：一座原版客运站（形状与原版 metacon 一致 —— `warehouses/warehouse.script.lua`）。
local function defaultTemplate(params)
	return {
		constructions = {
			{
				constructionFileName = DEFAULT_CON,
				modules = {},
				params = sanitizeParams(params),
			},
		},
	}
end

local function data_impl()
	return {
		createTemplateFn = function(_captureParams, params)
			local tpl = type(params) == "table" and params.aseCopyTemplate or nil
			if type(tpl) ~= "table" then
				-- 正常情况（空载卡片）会走到这里：安静地给一座普通客运站，不刷日志
				return defaultTemplate(params)
			end
			local out = deepCopy(tpl)
			if out == nil or type(out.constructions) ~= "table" then
				if debugPrint then
					debugPrint("[ASE] copy2: createTemplateFn 深拷贝失败（载荷异常）⇒ 退化成默认客运站")
				end
				return defaultTemplate(params)
			end
			return out
		end,
	}
end

-- loaderHelper:useFn 要求本文件先定义 data()，再按 `fileName@<名字>` 取函数。
function data()
	return data_impl()
end

return data_impl()
