-- 移除模块列 —— 工具注册
-- ★ rev 76 补漏：rev 75 只在 bg_editor_tool.script.lua 里加了 getDefinition_remove，
--   但忘了建本注册文件 ⇒ 分页里第三个条目（移除）从未被引擎创建。
--   引擎按 .res.lua 的 getDefinitionFn.fileName 找脚本函数，一个工具一份注册。
function data()
	return {
		type = "construction_tool",
		data = {
			getDefinitionFn = {
				fileName = "advanced_station_editor::/gui/construction/tools/bg_editor_tool.script@getDefinition_remove",
			},
		}
	}
end
