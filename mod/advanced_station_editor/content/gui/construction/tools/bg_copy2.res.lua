-- 车站复制工具 —— 工具注册
-- ★ rev 88 引入（当时叫「车站复制（第二种）」，第七个条目）。交互 = 对车站点一下「保存」，随后建筑页（RAIL 分类）
--   会多出一张与所选车站完全一致的火车站卡片，且**自动替玩家选中**（= 自动手持）
--   ⇒ 接下来就是原版建造流程：拖到空地上放下即可（预览/旋转/碰撞/造价全部白拿）。
--
--   实现走引擎自带的 MetaConstruction 机制（载体资源 bg_copy2_carrier.metacon
--   + createTemplateScript + `constructionTemplate = -1`），不是自研路径；
--   ★ rev 90：用户在游戏里对比两版复制工具后拍板——删第一种（bg_copy_station，
--   走 SimpleProposal.constructionsToAdd），保留本工具并更名「车站复制工具」。
--   机制全貌见 docs/车站复制与宽度上限-可行性分析.md 第 6.3 节。
function data()
	return {
		type = "construction_tool",
		data = {
			getDefinitionFn = {
				fileName = "advanced_station_editor::/gui/construction/tools/bg_editor_tool.script@getDefinition_copy2",
			},
		}
	}
end
