-- ============================================================================
--  本 mod 自己的样式表（mod 可以注册 CSS，不必覆盖原版）
-- ============================================================================
--
-- 【为什么需要这个文件】（rev 87，2026-10-15 用户实测反馈）
--
--   宽度上限工具的参数窗口里，`builtin.Slider` 渲染成了**一个小圆点**（拖不动）。
--   逐条取证后的根因链：
--     ① `gui/main/builtin.lua:68-70`：
--            builtin.Slider = react.DeclareBuiltinWithUserdata("Slider", function(sliderParams)
--                react.setStyleClasses(sliderParams.horizontal and "horizontal" or "vertical")
--            end)
--        它把滑块的样式类**整个覆盖**成 `horizontal` / `vertical`
--        （`react.lua:771`：`styleClasses = table.concat(...)`）⇒ 我们自己写在
--        `meta.class` 上的类名**不会决定尺寸**。
--     ② `gui/main/builtin.css.lua:1704-1711`：
--            Slider!horizontal ⇒ size = {-1, 16}
--            Slider!vertical   ⇒ size = {16, -1}      ← 16px 宽、高撑满
--        只有 `horizontal` 字段为真才走第一条；否则槽位只有 16px 宽。
--     ③ 结果：滑块被压进 16px 的盒子里 —— 玩家看到的就是"一个白点 + 数字"。
--
--   ★ 真正管用的做法（**订阅 mod 的实证**，不是推测）：
--     `C:/Users/Public/mod.io/10640/mods/6415575/content/range_panel.css.lua`
--        add("Slider!marangg-cargo-range-slider", { size = {440, 28} })
--     它同样传 `horizontal = true`，但**尺寸是从自己的 CSS 类来的**。
--     ⇒ 我们也注册一个类，把滑块钉成"控件列整宽 × 16"。
--
--   ⚠️ 类名不能带点：选择器解析在 `gui/main/stylesheetutil.lua` 里用
--      `level:gmatch("![%a%d%-]+")` 抓类名 ⇒ **只认字母/数字/连字符**。
--      旧的 `ase.widen.slider` 会被截成 `ase`（等于没生效）。
--
-- 【以后加规则】照 `add("元素!类名-带连字符", { ... })` 写；这个文件只要列进
--   `_content.json` 就会被引擎加载（与 6415575 的做法一致）。
function data()
	local result = {}
	local ok, stylesheetutil = pcall(function()
		return require "::/gui/main/stylesheetutil.lua"
	end)
	if not ok or stylesheetutil == nil or stylesheetutil.makeAdder == nil then
		-- 拿不到就返回空表：滑块退回引擎默认尺寸（不好看，但不会崩）
		return result
	end
	local add = stylesheetutil.makeAdder(result)

	-- 宽度上限工具的参数滑块。
	--   248 = CTRL(320) - WIDEN_VAL_W(64) - CGAP(8)，与 bg_editor_window.script.lua
	--   里的布局常量同源；改窗口宽度时这里要一起改（守卫 check_wide_station.py 会比对）。
	add("Slider!ase-widen-slider", { size = {248, 16} })

	return result
end
