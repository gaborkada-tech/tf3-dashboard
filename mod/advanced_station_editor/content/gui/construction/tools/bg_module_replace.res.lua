-- 替换（单模块）—— 工具注册
-- ★ rev 86：第四个条目。makeDefinition 由 bg_editor_tool.script.lua 的表驱动统一产出，
--   本文件只负责"把引擎指到那个函数上"（缺了它整条定义不会被创建 —— rev 76 踩过）。
function data()
	return {
		type = "construction_tool",
		data = {
			getDefinitionFn = {
				fileName = "advanced_station_editor::/gui/construction/tools/bg_editor_tool.script@getDefinition_module",
			},
		}
	}
end
