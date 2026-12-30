-- ============================================================================
--  bg_copy2_menu.res.lua —— 把建造页的猴补丁与"原地重建"挂上去
-- ============================================================================
--
-- `react-replacement-config` 是引擎给 mod 的**官方**入口
-- （定义见 `base/tealdef/scripts/react.d.tl:400-440` 的
--   `ReactReplacementConfigDesc { filePath, doReplaceFn, order }`），
-- 引擎在 **GUI 初始化、recipe 开始执行之前**调用 `doReplaceFn(replacementApi)`。
-- 我们现在只用它当"GUI 初始化钩子"来装猴补丁，**不再调用 `ReplaceRecipe`**：
--
--   ★ rev 78：曾经用 `replacementApi.ReplaceRecipe(建造窗口, 我们的包装)` 来换
--     `meta.localKey` 逼菜单重算。但引擎的替换表是**单槽**（`react.lua:445-455`），
--     蓝图 mod（blueprint_demo）也替换同一个 recipe ⇒ 后装者顶掉先装者 ⇒
--     蓝图点「模板管理」崩（`manager.lua:319` assert gameCtx）。详见
--     `docs/与Blueprint冲突-根因与修复方案.md`。
--     现在改成"**原地重新 addSingletonWindow + 换 localKey**"，
--     完全不参与 recipe 替换，双方各走各的。
--
-- ⚠️ `order` 现在**没有实际作用**（我们不再 ReplaceRecipe，谁先谁后都无所谓），
--    保留 9500 只是为了不改动已发布的资源描述、减少无谓 diff。
-- ⚠️ 少了本文件，`bg_copy2_menu.script.lua` 永远不会被执行
--    ⇒ 复制出来的车站在建筑页里根本不会出现（"点了没反应"）。
-- ============================================================================

function data()
	return {
		type = "react-replacement-config",
		data = {
			filePath = "advanced_station_editor::/gui/construction/tools/bg_copy2_menu.script",
			doReplaceFn = "install",
			order = 9500,
		},
	}
end
