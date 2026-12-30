--[[----------------------------------------------------------------------------
bg_copy2.lua —— 「车站复制工具（第二种）」的会话级载荷仓库

【这个工具跟第一种的区别】
  第一种（`copy` 槽）：点一下复制 → 再点一下用 `SimpleProposal` **自己**放下。
    优点：简单、可控；缺点：没有原版建造 GUI 的预览 / 旋转 / 碰撞染色 / 造价显示。
  第二种（`copy2` 槽）：点一下复制 → **在建筑页里注册一张卡片 → 自动选中它** →
    之后完全交给**原版建造 GUI** 手持与放置（用户需求 2 的原话：
    「与正常放置建筑流程一致」）。

【机制链：照抄引擎自己的 MetaConstruction 机制（不是自创）】
  原版「仓库」就是这条路（取证：`base/content/warehouses.zip!warehouses/warehouse.tl`
  + `warehouse.script.lua` 的 `createTemplateFn`）：

    ① **载体资源**（`bg_copy2_carrier.metacon.lua`）—— 一个 `MetaConstructionDesc`，
       带 `createTemplateScript`；它的 `createTemplateFn(captureParams, params)` 返回
       「要建造什么」，格式见 `bg_ops.buildCopyTemplate`：
           { constructions = { { constructionFileName, modules, params, transf } } }
       原版模块化车站自己也是这个格式（`modular_station.script.lua:107` 的
       `createTemplateFn`，轨道的值是 `/trainstation___/infrastructure/track/*.street_template`）
       ⇒ **模板里可以有 street_template 模块**，没有 `moduleRep` 限制
       （蓝图 mod 那句 `assert(moduleRep.find(...))` 是它自己的实现缺陷，不是引擎约束）。

    ② **把载荷送进建造器**：建造器是 `builtin.type.ConstructionAction.ConstructionBuilder`
       （`construction_react_util.tl:3167-3177`）——
           constructionBuilder.constructions       = 要建的资源名列表
           constructionBuilder.constructionTemplate = -1   （-1 = "问资源自己的 createTemplateScript"）
           constructionBuilder.params               = **会被原样交给 createTemplateFn / updateFn**
       所以只要把 `constructions` 换成载体、把模板塞进 `params`，建造器就会用我们的模板。
       **载荷完全走数据通道 —— 不需要跨 VM 共享内存**
       （这一点很关键：`createTemplateFn` 跑在内容脚本 VM 里，读不到 GUI VM 的模块状态）。

    ③ **卡片**：`getConstructionDefinitions` 是唯一入口
       （`forEachDefinition` 用 `constructionReactUtil.getConstructionDefinitions` 这个字段名
        取值 ⇒ 猴补丁生效）；把载体那一条从列表里摘掉（**"隐藏载体"**），
       再克隆一份改成我们这张卡片（`resName` 用假名、`constructions = {}`）。

    ④ **自动手持**：`builtin.List` 那一层拿到 `ConstructionDefinitionsListAPI.getDefinition(index)`，
       找到 `resName` 对应的下标后调 `params.onSelect(index)` —— 这一步等价于玩家自己点了那张卡。

【为什么状态放在这个文件】
  `bg_editor_tool.script.lua`（写）与 `bg_copy2_menu.script.lua`（读）必须看到**同一张表**。
  `base/init.lua` 的 `_ug_loadedModules` 按**解析后的绝对路径**缓存 ⇒ 两处都用**绝对路径**
  `ug_require` 同一路径只会实例化一次（与 `bg_state.lua` 的做法一致）。
  ⚠️ 别改成本文件里塞 `api.*` 调用 —— 它是纯数据 + 纯函数，要在离线单测里被 require。

------------------------------------------------------------------------------]]

local M = {}

--- 载体资源名（**必须与 `bg_copy2_carrier.metacon.lua` 实际加载出来的资源名逐字一致**）。
--   加载路径 = `_content.json` 里的 `gui/construction/tools/bg_copy2_carrier.metacon.lua`
--   ⇒ 资源名 = `<modId>::/<去掉 .lua 的路径>`。
M.CARRIER = "advanced_station_editor::/gui/construction/tools/bg_copy2_carrier.metacon"

--- 当前"待放置的复制车站"（nil = 还没有复制过）。
--   字段：{ id, resName, name, description, srcRes, constructionFileName, template }
M.payload = nil

--- 载荷版本号：**每次 publish 都 +1**。
--   作用与蓝图 mod 的 `library.getRevision()` 一样 —— 建造菜单的
--   `react.useStateLazy(getSublists)` 只算一次，必须靠"换 localKey"把节点身份打掉才会重算
--   （见 bg_copy2_menu.script.lua 里 wrapper recipe 的 `meta.localKey`）。
M.rev = 0

--- 给第 n 个复制件造一个**假资源名**。
--   它只是个**键**（用来在列表里认出自己那条卡片），不是真资源 ⇒ 不要拿去 `api.res.*.find()`。
--   蓝图 mod 用的是同样的手法（`library.resourceName(id)`）。
function M.resNameFor(n)
	return "advanced_station_editor::/copy2/saved_" .. tostring(n or 0) .. ".metacon"
end

--- 发布一份新载荷（工具脚本"点击复制"时调用）。
-- @param template  见 `bg_ops.buildCopyTemplate`（必须是纯表）
-- @param info      { constructionFileName, name, description, srcRes }
-- @return payload
function M.publish(template, info)
	info = info or {}
	M.rev = M.rev + 1
	local p = {
		id = M.rev,
		resName = M.resNameFor(M.rev),
		name = info.name,
		description = info.description,
		srcRes = info.srcRes,
		constructionFileName = info.constructionFileName,
		template = template,
	}
	M.payload = p
	return p
end

--- 清掉载荷（"隐藏卡片"：玩家松开这个工具之后卡片就不该再留在建筑页里）。
--   ★ 必须**同时**把 rev +1 —— 否则菜单不会重建，卡片会一直挂在列表里（视觉上像没生效）。
function M.clear()
	if M.payload == nil then return false end
	M.payload = nil
	M.rev = M.rev + 1
	return true
end

function M.get()
	return M.payload
end

--- 待选中的卡片 resName（工具点完"保存"之后写，建造菜单侧读走并清空）。
--
-- 为什么走这个"信箱"而不是直接调用：工具脚本与建造菜单侧**不是同一个被加载的实例**
--   （`.res.lua` 的 `filePath` 走的是引擎自己的脚本装载器，与 `ug_require` 的缓存不同）
--   ⇒ 只能通过一个双方都 `ug_require` 的**共享模块**传话。本文件就是那个落点。
M.pendingResName = nil

function M.requestSelect(resName)
	if type(resName) ~= "string" or resName == "" then return end
	M.pendingResName = resName
end

--- 取走待选请求（读一次就清空 ⇒ 建造菜单的每一帧只会处理一次）。
function M.takeSelectRequest()
	local r = M.pendingResName
	M.pendingResName = nil
	return r
end

function M.revision()
	return M.rev
end

--- 载荷是否"可用"（字段齐全 + 模板里至少有一座建筑）。
--   纯函数 ⇒ 离线单测直接喂假数据。卡片侧用它决定"要不要真的加这张卡"。
function M.isUsable(p)
	if type(p) ~= "table" then return false end
	if type(p.resName) ~= "string" or p.resName == "" then return false end
	if type(p.template) ~= "table" then return false end
	local cs = p.template.constructions
	if type(cs) ~= "table" or type(cs[1]) ~= "table" then return false end
	if type(cs[1].constructionFileName) ~= "string" or cs[1].constructionFileName == "" then return false end
	if type(cs[1].modules) ~= "table" then return false end
	return true
end

return M
