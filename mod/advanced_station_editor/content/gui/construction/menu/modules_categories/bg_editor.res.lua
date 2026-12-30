-- 车站「配置」页新增分页：扳手分页
--
-- 收集处：gui/construction/construction_react_util.tl 的 getMenuCategories()
--     api.res.genericRep.getAllOfType("menu_category")   ← type 字段就是索引键
--   然后把「每个 definition 的 menuCategory.categories」按 category 归组。
--   ⚠️ 只有**至少活了 1 个定义**的分类才会进入结果 ——
--     而 MODULES 菜单还会按 definition.moduleType 把定义再过滤一遍
--     （见 bg_editor_tool.script.lua 里 MODULE_TYPE 的说明）。
--     工具那边忘了填 moduleType，这个分页就会整页不出现。
--
-- name / icon 的写法照搬原版 modules_categories/*.res.lua：
--   · name 用 _() 包住本地化键（原版写 _("Platforms")）
--   · icon 写**基础名**（不带 @2x），引擎自己挑 @2x 版本
function data()
	return {
		type = "menu_category",
		data = {
			category = "modules_editor",
			order = 6000,
			name = _("ase_page_name"),
			icon = "::/gui/entity_window/icons/symbol_wrench.tga",
			menu = "MODULES",
		}
	}
end
