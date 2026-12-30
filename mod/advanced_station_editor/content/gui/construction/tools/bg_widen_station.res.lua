-- 宽度上限修改 —— 工具注册
-- ★ rev 86：第六个条目。把车站资源换成 mod 内置的宽版车站资源
--   （content/stations/rail/modular_station_wide/，由 tools/gen_wide_station.py 生成），
--   从而把宽度上限从原版 25 格改成设置窗口里那个值。
function data()
	return {
		type = "construction_tool",
		data = {
			getDefinitionFn = {
				fileName = "advanced_station_editor::/gui/construction/tools/bg_editor_tool.script@getDefinition_widen",
			},
		}
	}
end
