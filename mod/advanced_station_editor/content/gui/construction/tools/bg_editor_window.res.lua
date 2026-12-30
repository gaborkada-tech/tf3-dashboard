--[[----------------------------------------------------------------------------
bg_editor_window.res.lua —— 把独立窗口的引导插件挂到游戏的「模组入口」扩展点

扩展点定义：gui/main/mod_entry_point.d.tl
    global record ModEntryPoint
        ModEntryPointExtension : ExtensionPoint0
    end
渲染处：gui/main/game.tl:83
    local pluginInstances = gui_react_util.usePlugins(mod_entry_point.ModEntryPointExtension)
  ⇒ 插件返回的节点会被放进 EntryPoints 的 FloatingLayout 里（顶层浮动层）。

写法参考：社区 mod `devers_1` 的 devers_menu.res.lua
    { type = "react-plugin ::ModEntryPointExtension",
      data = { filePath = "<modId>::/<脚本>@<导出名>", order = N } }
  · `order` 决定多个插件的渲染次序（小在前）；
  · `filePath` 必须写 **<modId>::/** 前缀 —— 只写 "/xxx" 会被解析到 base 命名空间而找不到。
------------------------------------------------------------------------------]]

function data()
	return {
		type = "react-plugin ::ModEntryPointExtension",
		data = {
			filePath = "advanced_station_editor::/gui/construction/tools/bg_editor_window.script@AseWindowBootstrap",
			order = 100,
		},
	}
end
