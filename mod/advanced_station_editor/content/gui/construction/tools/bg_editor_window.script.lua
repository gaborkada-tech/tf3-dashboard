--[[----------------------------------------------------------------------------
bg_editor_window.script.lua —— 「插入/替换模块列」的**独立设置窗口**（路线 B）

为什么要有它（2026-10-12）：
  两个工具原先把参数放在**原版建造参数窗口**（左栏「设置」面板）里。
  那个窗口是**全局单例**，参数管道被多个 mod 猴补丁；其中
  「Cargo & Passenger Station Range」(mod.io 6415575) 会
    · 猴补丁 `construction_react_util.getConstructionDefinitions`，
      对部分定义 **`definition.params = params`（整表替换成新数组）**；
    · 通过全局 modifier 往实体 `desc.params` 追加参数
      ⇒ `hasEntityParams()`（construction.tl:1668）恒真 ⇒ 本该自动隐藏的参数窗口不隐藏。
  于是那块面板会变成「有标题『设置』、正文空白、能透视草地」。

  ★ 根治办法：我们的工具**一个原版参数都不贡献**（见 bg_editor_tool.script.lua），
    自己开一个窗口。谁去改原版参数管道都伤不到我们。

本文件负责：
  · `AseEditorWindow` —— 我们自己的窗口 recipe（类型 / 资产 两个控件）；
  · `AseWindowBootstrap` —— 挂在 `ModEntryPointExtension` 上的插件，
    每帧裁决「该不该开窗」并调用窗口 API。

窗口显示规则（rev 67，判据 = **事件**而非频率）：
  工具侧 wrapper 把"世界动作 fn"包了一层 ⇒ 引擎把我们的动作**挂上 / 摘下工具栈**时
  回调 `bg_state.noteActionMount / noteActionUnmount`（`state.actionHeld`）；
  插件每帧读 `bg_state.activeTool()` ⇒ 手持本工具即弹出；
  切换工具 / 切到别的分页 / 关掉建造菜单 ⇒ 动作被卸载（或分页 tab 不可见）⇒ 自动收起。
  另有兜底（仅在事件链未接上时生效，日志会标 `事件链=未接上`）：帧计数 + 世界侧证据。

------------------------------------------------------------------------------
★★ 三条必须遵守的硬规矩（都是 2026-10-12 用崩溃换来的）★★

【规矩 1】窗口 recipe **必须**用 `react.RegisterWrapperRecipe(名, builtin.Window, fn)` 注册。
  绝不能用 `react.RegisterRecipe`。
  依据（原版 32 处窗口**无一例外**都这么写，例如
  `gui/line_vehicle_mgmt/manager_window.tl:8214`、
  `gui/construction/construction.tl:3071` 的 ConstructionParamsWindow）：
    · `builtin.Window` 是 `DeclareBuiltinWithUserData("Window", fn)`，它的 recipeId 来自
      **C++ 侧注册表**（`react.lua:422-428` 用 `_react.builtin[name]`）。
    · `RegisterWrapperRecipe` 会把 `wrappedRecipeFn` 一路传给引擎
      （`react.lua:409-412` → `RegisterRecipeInner(..., wrappedRecipeFn)`），
      C++ 的 BuiltinWindow 就是靠这条链**认出「这个 recipe 是窗口」**。
    · 用 `RegisterRecipe` 注册 ⇒ 引擎只当它是普通自定义 recipe ⇒ 窗口树挂进
      `WindowContainer` 时 `UI::react::NodeStorage::Get` 取不到节点 ⇒
      **`Assertion 'id >= 0 && id < (int)m_data->nodes.size()' failed` ⇒ 闪退**。
      （实测：点「插入模块列」→ 日志先打 `[ASE] 窗口： 打开`，紧接着就是该断言。）
  已加静态防回归检查：`tools/check_window_recipes.py`（文件里出现 `builtin.Window{`
  就必须出现 `RegisterWrapperRecipe`）。

【规矩 2】窗口里的每个节点都**必须自带显式尺寸**。
  原版窗口靠 `gui/**/*.css.lua` 里的类给尺寸；我们的 mod **没有样式表** ⇒ 不给
  `styleSheet.size` 就得不到尺寸。参考社区 `blueprint_demo`（mod.io 6416877）
  的 `content/blueprint/ui.lua`：`ui.sized(w,h) = {styleSheet = styleutil.makeStyle{size={w,h}}}`，
  且其 `manager.lua` 的两个窗口正是本文件的写法来源。
  ⚠️ 踩坑记录：`builtin.ToggleButtonGroup` 的 Lua 实现（`builtin.lua:807-947`）
     在返回 BoxLayout 时**不透传 `param.meta`** ⇒ 给它设 `styleSheet` 是**无效**的，
     尺寸只能来自 CSS ⇒ 本窗口改用 `builtin.Button`（`blueprint_demo` 已验证可用）。

【规矩 3】字号一律用**类**（`font-scale-*`），不要写死 `fontSize`。
  `gui/main/font_scaling.css.lua` 里这三档由引擎按玩家设置挂在根节点上：
      `!font-small` / `!font-medium` / `!font-large`（body = 14 / 17 / 19 px）
  ⇒ 写 `meta.class = "font-scale-body"` 才能**跟随游戏字号设置**（玩家需求 1）。
  这也是原版参数面板用的类（`construction_desc_react_util.tl:912`、
  `construction_react_util.tl:1219` 都用 font-scale-body）⇒ 观感与旧面板一致。

【规矩 4】插件里的**每帧采样状态必须"本次注册私有"**，且判据必须用**幂等的量**。
  `react.useRef` 是 `callingRecipeCtx:declareRef()`（`react.lua:484-487`），**按实例**存储；
  插件实例被重建（切分页 / GUI 重载）时会拿到全新 ref ⇒ `if not installed:get() then
  react.onStep(…) end` 会**再注册一个** handler，而旧的那个没被摘掉 ⇒ 采样状态放模块级
  会被两个 handler 抢。⇒ 状态一律放**注册闭包内**，另加令牌仲裁兜底多实例（`arbitrateHandler`）。
  ★★ 但真正的病根不是多实例（rev 65 实测订正）★★
    日志里 `插件 handler 注册 #1` 只出现一次 ⇒ **只有一个 handler**，却仍然出成对的
      `窗口工具：insert（帧计数 22/22）` / `窗口工具：nil（帧计数 22/22）`
    ⇒ **同一个 `onStep` 回调一帧内被引擎调用了两次**。
    "相邻两次采样的差值"这种判据**不幂等**：第一次消费掉差值（判活）、第二次读到 0（判死）
    ⇒ `heldFrames` 每帧被清零 ⇒ 窗口永远不弹（玩家报「直接进分页也没有窗口」）。
  ⇒ 判据换成**幂等**的「帧计数最后一次推进距今多久」（`bg_state.noteAdvance` +
    `aliveFromAdvances`，时间窗口 `ALIVE_WINDOW`）；`heldFrames` 同时改成"净增/缓降"。
  日志判据：`[ASE] 窗口工具：… step=N`，相邻两条 step 只差 1 却时间戳不同 ⇒ 一帧两次。

【规矩 5】**按钮里的文字居中 = 不要给内容 TextView 显式尺寸**。
  `builtin.css.lua:178` 的 `Button::Layout > * { gravity = {0.5,0.5} }` 居中的是
  **子节点那个盒子**。给它"整按钮宽"的显式尺寸 ⇒ 盒子铺满、文字在盒内左对齐 ⇒ 看起来没居中。
  去掉尺寸后子节点收缩到文字自然宽，再被 gravity 居中 ⇒ 真正居中。
  依据 = 官方示例 `blueprint_demo`（mod.io 6416877）`content/blueprint/ui.lua` 的
  `ui.textButton` / `ui.managerButton`：content 就是
  `builtin.TextView{ text = label, meta = { class = "font-scale-annotation" } }`（无 styleSheet）。
  ⚠️ 别试图用 `sheet.textAlignment` 解决 —— rev 63 试过，无效（原因见 `sizedStyle` 上方）。

【规矩 6】窗口开关与标题的判据必须是**事件**，不能是"频率"（rev 67 定稿）。
  玩家一共报过三个现象：
   ①「插入工具打开的是替换的窗口，反之亦然」（工具认反）
   ②「切换分页、甚至退出车站配置都不关设置面板」（判活收不住）
   ③「打开插入之后，设置窗口闪一下就消失了」★ 本轮 ★
  ⇒ 前**五**版（rev 62~66）的判据全部作废，逐条实测留证：
    · `params.isActive` —— 鼠标模式下对**每个**条目都是 true
      （`construction.tl:313` 初值就是 `not isGamepadInputMode()`；
        唯一的复位点 `abortAction`（`:315-333`）在非 gamepad 时直接 return）；
    · 世界侧回调（filter / onHover / onSelect）—— 鼠标模式下**两个动作的 Selector
      同时活着**⇒ 两个 `filter` 每帧都被调用、互相覆盖
      （实测日志：世界侧证据在 insert/replace 之间**隔帧交替**）⇒ 判不出是哪一个；
    · 帧计数 / 时间窗口 —— ★ 前提就是错的 ★ React GUI **不按帧渲染**（只在状态
      变化时重渲），实测帧计数**停在 1/1 一动不动**，而时间窗口是 0.15 秒
      ⇒ 一秒里 85% 的时间被判"已卸载" ⇒ **窗口闪一下就消失**（正是现象 ③）。
      另有污染源：工具侧那个 `react.onStep` 心跳**永不被摘掉**（引擎没有注销接口）
      ⇒ 计数一直涨 ⇒ 判定恒真 ⇒ **窗口永不关**（现象 ②；实测两槽计数从 2/2
      恒等地涨到 4574/4574）。
    · `debug.getupvalue` 借引擎闭包（rev 66）—— 实测日志
      `[ASE] 窗口探针：装入失败（no-debug-lib）`：**mod 沙盒里没有 `debug` 库**。
  ⇒ 正解 = 用引擎自己的**挂载事件**：
        · 引擎只把"当前生效定义"的动作 propagate 上工具栈
          （`construction.tl:4710-4714`，= `isActionActive` 语义，`:759`）；
        · `useAction` 换动作时先 `unbindAction`（`react.lua:599-609`）；
        · 建造工具在工具栈里只有一个 entry（`construction.tl:4868`）
          ⇒ **任一时刻至多一个工具的动作挂着**，切换时旧**必然** unmount、新**必然** mount。
    实现 = 把 `params.setActionFn` 包一层（见 bg_editor_tool 的
    `withWrappedSetActionFn` / `wrapActionFn`），在两个事件里写
    `bg_state.actionHeld`；窗口读 `bg_state.activeTool()`。
    另有一道**不依赖 debug、也不依赖事件**的闸门：分页 tab 可见性
    `isVisible(tabId .. ".tab")`（id 可推断，且带"没见过真就绝不判假"的保护）。
  ⇒ ⚠️⚠️ 工具脚本里**绝对不要**给 wrapper 挂 `react.onStep` 心跳 —— 引擎没有注销
     接口，注册了就永远在跑，"窗口永不关"正是它造成的。
  ⇒ ⚠️ 也**不要**再用"条目的渲染频率"判活（现象 ③ 的根因）。

其他注意：
  · `initialVisible = true` 是必须的（原版参数窗口用 false 是因为它平时要藏着）。
  · `initialX/initialY` 是**在"剩余可用空间"里的比例**（0 = 贴左/上，1 = 贴右/下，
    0.5 = 居中）：交叉验证依据 —— 居中对话框写 `{0.5, 0.5}`
    （`mod_manager_react_util.tl:3679`）、右侧实体窗口写 `initialX = 1, initialY = 0`
    （`view_manager.tl:310`）。⇒ **右侧垂直居中 = {1, 0.5}**（玩家需求 2）。
  · children 数组里**绝不能有 nil 空洞**（那正是 NodeStorage 断言最容易的来源）；
    所有文本都用 `or ""` 兜底、下拉 items 为空时补一项占位。
  · 资产行的下拉**始终存在**（只是 items 随类型变），避免"节点类型在两个分支间切换"。

------------------------------------------------------------------------------]]

local react = ug_require "::/gui/main/react.lua"
local builtin = ug_require "::/gui/main/builtin.lua"
local styleutil = ug_require "::/gui/main/styleutil.tl"
local engine_react_util = ug_require "::/gui/main/engine_react_util.tl"
local game_react_globals = ug_require "::/gui/main/game_react_globals.tl"
local mod_entry_point = ug_require "::/gui/main/mod_entry_point.tl"

local state = ug_require "advanced_station_editor::/bg_editor/bg_state.lua"

--- 布局方向别名（`builtin.type.Orientation` 在两个脚本里反复用到）。
local H = builtin.type.Orientation.Horizontal
local V = builtin.type.Orientation.Vertical

--- 取翻译串；拿不到 / 拿回键名 ⇒ 回落键名（绝不把 nil 塞进控件）。
local function tr(key)
	local ok, s = pcall(function() return _(key) end)
	if ok and type(s) == "string" and s ~= "" and s ~= key then return s end
	return key
end

local function log(...)
	if debugPrint then
		local parts = { "[ASE]" }
		for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
		debugPrint(table.concat(parts, " "))
	end
end

-- ===== 帧采样（窗口开关的判据） ==============================================
--
-- 工具侧 wrapper recipe 每帧把 `state.ui.frames[slot]` +1（见 bg_editor_tool.script.lua）；
-- 本文件的插件采样它，判定"本条目此刻还在不在渲染"。
--
-- ★★ 判据是"帧计数最后一次推进距今多久"（时间窗口），**不是"相邻两次采样的差值"** ★★
--   为什么（2026-10-12 rev 65 实测取证）：
--     · rev 62 用"时间戳 + 0.3 秒超时"⇒ 切分页时旧条目多渲染一两帧刷了时间戳
--       ⇒ 之后 0.3 秒仍算"手持" ⇒ 窗口被重新 add ⇒ 玩家看到**闪一下**。
--     · rev 63/64 改成"帧计数差值"⇒ 1 帧内收敛，不闪了。但日志（玩家报
--       "直接进车站编辑页也没有窗口了"）里出现成对记录：
--         `窗口工具：insert（帧计数 insert=22 replace=22）`
--         `窗口工具：nil   （帧计数 insert=22 replace=22）`  ← 同一计数、结论相反
--       ⇒ 插件的 `react.onStep` 回调**一帧内被引擎调用了两次**：第一次消费掉差值
--       （判活），第二次读到差值 0（判死）⇒ `heldFrames` 每帧清零 ⇒ 窗口永远攒不够
--       `OPEN_FRAMES` ⇒ **再也不弹**。
--       ⚠️ 这不是"多 handler 并存"（`handler 注册 #1` 日志只出现一次），
--          就是单个回调被调多次 ⇒ 仲裁救不了，`tol` 容错也只是"够用"。
--     · 正解 = 把判据换成**幂等**的量：「计数器最后一次推进距今多久」。
--       同一帧调 1 次还是 5 次，读到的都是同一个时间戳 ⇒ 与调用次数/帧率无关。
--       实现 = `bg_state.noteAdvance` + `bg_state.aliveFromAdvances`（均有离线单测）。

--- 打开窗口前要求"连续多少帧都看到工具在手"。
--   ★★ rev 67：判据换成**事件驱动**（世界动作挂载表 `state.actionHeld`）之后，
--     这个去抖只剩一个用途 —— 吸收"切换工具"那一帧的空档：旧动作**先卸载**、
--     新动作**后挂载**，若 unmount 早于 mount 到达，就会有一帧 `tool = nil`。
--   取 1：配合"净增 / 缓降"（命中 +1、未命中 -1），偶发一帧 nil 根本不会把
--   手上已有的计数打掉 ⇒ 手感就是"点一下就出来"。
--   （旧值 3 是为了压掉"帧计数抖动"造成的闪烁 —— 那个抖动已被证明是
--     "React GUI 不按帧渲染"导致的假信号，rev 67 已弃用该判据。）
local OPEN_FRAMES = 1

--- 手持去抖计数的**上限**。
--   ★★ rev 68 实测订正（关键）：没有上限的"净增 / 缓降"会让窗口**关不掉** ★★
--   玩家报「切换到别的分页，窗口不消失」。根因：手持期间插件 `onStep` 每帧都跑
--   （≈60 次/秒），`heldFrames` 一路涨到 **4779**（≈80 秒手持）；放开后每帧只 -1
--   ⇒ 要 ≈80 秒才跌到 `OPEN_FRAMES` 之下 ⇒ 窗口一直不收。
--   上限取 `OPEN_FRAMES + 2`：只比阈值高一点 ⇒ ① 手持时照样扛得住"切换工具那一帧
--   旧动作先卸载、新动作后挂载"的一两帧 nil；② 真放开时最多 3 帧就归零 ⇒ 立刻收窗。
--   （计数推进逻辑在 `bg_state.advanceHeld`，有离线单测。）
local HELD_CAP = OPEN_FRAMES + 2

--- 关闭方向的去抖。比打开方向保守：真的松开工具时 `tool` 每帧都是 nil，
---   3 帧就攒够 ⇒ 收起依然干净；而偶发的一两帧 nil 不会误关窗口（不会闪）。
--- ★ rev 71（实验，玩家要求）：置 0 = 关闭方向**不做去抖**，判定一旦说"不要"就当帧收窗。
---   目的：消掉切分页时兜底标题（现文案「设置」）闪现的那几帧。若实测出现窗口误闪/抖动，
---   还原方法：把这个数字改回 3 即可（其余逻辑都不用动）。
local CLOSE_FRAMES = 0

--- 存活窗口（秒）：帧计数停止推进超过这么久 ⇒ 认定条目已卸载。
--   ★ 为什么要比"1 帧"宽松：`os.clock()` 粒度约 1ms，而"停止推进"的确认至少需要
--     一整帧。取 0.15s（60fps ≈ 9 帧、30fps ≈ 4.5 帧）—— 足够容忍一次卡顿。
--   ⚠️⚠️ rev 67：这一整套（帧计数 + 时间窗口 + 世界侧证据）**只是最后兜底**，
--     而且**已被实测证伪** —— React GUI 不按帧渲染，帧计数会长时间停住，
--     于是这个 0.15 秒窗口会把"真的手持"判成"已放开"（现象 ③"闪一下就消失"）。
--     主判据是**事件驱动**的 `bg_state.actionHeld`（见规矩 6）；
--     这里的 `alive` 只在"挂载事件链完全没接上"的极端环境才被用到
--     （日志里会打印 `事件链=未接上`，一眼可辨）。
local ALIVE_WINDOW = 0.15

--- ★ 世界心跳的过期阈值（rev 70）。
--   rev 69 实测定论：切分页时引擎对我们可读的四个信号（tab 节点可见性 / 工具栈
--   variant / 动作挂载表 / onPausedChange）**全部不动** —— 那四条路对"换页"失明。
--   唯一的活信号：世界侧回调（filter，只被"当前生效工具"触发）在工具被换下后
--   **彻底停调**。⇒ 手持状态下若超过这么久没有任何心跳（世界回调 / 窗口交互），
--   就把"手持"降级为"没手持"⇒ 窗口收起。
--   ★ 误关是自愈的：工具其实还在手里时，任何一次 filter 调用都会让判定立刻
--     恢复 ⇒ heldFrames 重新攒到 OPEN_FRAMES ⇒ 窗口重开（最多闪一下）。
--   取 5 秒：比"用户看窗外发呆"短、比"在窗口里选下拉"长（选下拉本身也会盖心跳）。
local HEARTBEAT_STALE = 5

--- 单调时钟（秒）。优先 `os.clock()`（进程 CPU 时间：单调、不受系统时间调整影响，
--   且与"游戏被暂停"无关 —— 暂停时 CPU 时间仍在走，判活照常）。
--   ★ 模块加载时探测一次；**拿不到就返回 nil**，采样自动回落到"帧计数差值 + 容错"
--     路径（见插件里的分支）⇒ 任何环境下窗口都不会整个失灵。
local nowSeconds
do
	local ok, t = pcall(function() return os.clock() end)
	if ok and type(t) == "number" then
		nowSeconds = function() return os.clock() end
	else
		nowSeconds = function() return nil end
	end
end

-- ===== 尺寸 / 小工具 =========================================================
--
-- ★ 尺寸对齐**原版「设置」面板**（2026-10-12，玩家要求"还原以前的样式"）。
--   权威依据 `gui/construction/construction.css.lua`：
--     · `Window!construct-settings`  minSize = {400, -1} / maxSize = {400, 460}  （:653）
--     · `!construct-settings ParamsListComp` minSize = maxSize = {384, -1}       （:661）
--     · `!construct-settings ParamsListComp !param-row` padding-bottom = 5       （:667）
--   九宫格边框（`builtin.css.lua:1946` 的 surface/contour.tga，切片 `{0,40,42,92}`）
--   只是**绘制**、不占布局 ⇒ `Window` 的 minSize 说的就是**内容区宽 400**。
--
-- ★★ rev 62 的两条硬知识（都是玩家报的问题换来的）★★
--   【1】控件高度不能随便压 —— `Button` 的 CSS 内边距是 `padding = {8,8,8,8}`
--        （`builtin.css.lua:143`），`ComboBox::DisplayEntry` 是 `{8,12,8,12}`
--        （`:501`，顺序 = CSS 的 上/右/下/左）。rev 61 把行高压到 28 ⇒ 内容区只剩
--        28-16 = 12px，而字体类 `font-scale-body` 在 medium 下是 17px（行盒 ~20px）
--        ⇒ **按钮与下拉框里的文字被上下各切掉一截**（玩家截图 `高速铁轨` / `轨道`）。
--        ⇒ 行高必须 ≥ 16 + 行盒 ≈ 36，本版取 **40**（大字号档 19px 也放得下）。
--   【2】那两颗类型按钮"太大"是**宽度**问题（rev 61 两颗各占控件列一半 = 122px），
--        本版改成固定 100px 并左对齐，高度 36（比行高 40 矮一点，靠上下 spacer 居中）。
--        ★ 同时把它的内边距清成 0（`sheet.padding`）—— 留 8/8 的话内容区只有 20px，
--          正好顶在行盒上会切字；清零后 36 全是内容区，`Button::Layout > *` 的
--          `gravity = {0.5,0.5}` 会把文字居中（`builtin.css.lua:178`）。
--          ⇒ 36 是**双保险值**：即便 `padding` 赋值不被引擎接受（该属性在
--             `styleutil.makeStyle` 的映射表里没有，只能手工塞），内容区也还有
--             36-16 = 20 = 行盒高度，不会被切。
--        ⚠️ `styleutil.makeStyle` **不支持 padding**（`gui/main/styleutil.tl` 只认
--           borderColor/color/backgroundColor*/backgroundImage*/fontSize/borderWidth/
--           size/anchorPoint）⇒ 只能 makeStyle 之后再往 StyleSheet 上塞。

local W = 350            -- `text()` 的兜底宽度（实际调用全都显式传宽；真实总宽 = CONTENT_W = 468）
local RH = 40            -- 行高（≥ 控件内边距 16 + 行盒 ~20；见上面【1】）
local SIDE = 12          -- 左右留白（玩家需求 rev 62-1：标签要离窗口边有点距离）
local TOP = 14           -- 上留白
local VGAP = 10          -- 两行之间
local COL = 116          -- 左侧标签列宽（rev 71 由 98 加宽：「长度建造模式」6 个汉字
                         -- 在大字号档 19px 下 ≈114px，98 会切字；英文标签仍放得下）
local CGAP = 8           -- 标签列↔控件列、以及两个按钮之间的间距
-- 控件列宽（= 下拉框宽，= 按钮行总宽）。
--   ★ rev 83（用户截图：中文说明文字被折成两行「…最长的轨 / 道和站台」、
--     英文两颗模式按钮文字仍然出框）——**用户建议"把窗口拉长、按钮加宽"**。
--   取 320 的依据（都按最坏档 19px 算）：
--     · 中文说明 `插入长度跟随车站最长的轨道和站台` = 16 em ⇒ 304px ⇒ **一行放得下**；
--     · 英文模式按钮 `Follow selection` = 7.25 em ⇒ 138px；
--       按钮宽 = (320 - 8) / 2 = 156，去掉余量后还有 144px ⇒ **正文类就够，无需缩字**；
--     · 英文说明（23.5 em）仍然是两行 —— 这行本来就长，两行是正常观感。
local CTRL = 320
local BTN = 100          -- 类型按钮宽（rev 62-3：比 rev 61 的 122 小一圈）
local BTN_H = 36         -- 类型按钮高（居中于 RH 高的行里；见上面【2】的双保险说明）

-- ★ rev 86：「宽度上限修改」工具那一行用的两个尺寸。
--   SLIDER_H：`builtin.css.lua:1704` 里 `Slider!horizontal` 的 size 是 `{ -1, 16 }`
--     （宽度自适应、高 16）⇒ 给它 16 高、外面用 spacer 在 RH 的行里居中。
--   WIDEN_VAL_W：滑动条右侧的**数值回显**宽度。滑动条自己不显示数字，
--     没有回显玩家就不知道自己设了几格。
local SLIDER_H = 16
local WIDEN_VAL_W = 64
-- ★ rev 87：滑块自己的宽度 —— 这条**必须**与 `content/bg_editor/bg_ui.css.lua` 里
--   `Slider!ase-widen-slider` 的 size 保持一致（守卫 check_wide_station.py 会比对两个数），
--   因为尺寸最终由 CSS 类决定（原因见 widenSlider 里的长注释）。
local WIDEN_SLIDER_W = CTRL - WIDEN_VAL_W - CGAP
-- rev 72：模式按钮改用新文案「跟随最长 / 跟随选中」（rev 82 定稿）。
--   rev 72 当时是「车站最大长度」6 个汉字，在大字号档 19px 下 ≈114px，原 100px 会切字
--   ⇒ 两颗按钮平分控件列：(CTRL - 8) / 2，正好放得下且总宽仍是 CTRL。
--   ★ rev 82：中文文案变成「跟随最长」（4 个汉字 ≈76px）⇒ 余量更大；
--     真正的压力在英文档（`Follow longest` 6.4 em / `Follow selection` 7.25 em）。
--   ★ rev 83：CTRL 加宽到 320 ⇒ 按钮各 156px，英文两颗在**正文类**下就放得下
--     （缩字号那套逻辑仍保留作兜底，见 `sharedButtonStyle`）。
local BTN2 = (CTRL - CGAP) / 2

--- 字号类（规矩 3）。跟随游戏字号设置 small / medium / large。
--   `gui/main/font_scaling.css.lua:88-115` 的权威数值：
--     font-scale-body       = 14 / 17 / 19 px（small / medium / large）
--     font-scale-annotation = 12 / 15 / 17 px
--   ⇒ `annotation` 是**小一档**的正文类，正好用来"挤不下时降一级"。
local FONT_BODY = "font-scale-body"
local FONT_SMALL = "font-scale-annotation"
--- 最坏档字号（px）= body@large。用途：① 说明文字按它折行；② 按钮"够不够放"的判据。
local FONT_PX_MAX = 19
--- `annotation` 类的最坏档（large）= 17px。
local FONT_PX_SMALL_MAX = 17
--- 精确字号档（px，从大到小）：连 `annotation` 都放不下时，直接写进
--   `StyleSheet.fontSize`（`api.gui.StyleSheet` 的正式字段 —— 见 `api/gui.d.tl:37`
--   与 `styleutil.makeStyle` 里显式的 `styleTable.fontSize` 分支）
--   ⇒ 不再受"当前 UI 字号设置"影响，需要多小就多小。
local FONT_PX_FIT = { 17, 16, 15, 14, 13, 12, 11, 10 }
--- 按钮文字两侧的保守余量（px）：宁可早一点缩字，也不要贴边/出框。
local BTN_TEXT_INSET = 8
--- 模式按钮（「跟随最长 / 跟随选中」）专用的余量，比类型按钮更大。
--   ★ rev 82：英文 `Follow selection`（7.25 em）在 inset=8 时算下来是 15px，
--     理论余量只剩 1.25px —— 估算略偏窄就会出框（用户第 3 次反馈"还是显示不全"）。
--     收紧到 12 ⇒ 可用 106px，`Follow selection` 落到 14px（余 4.5px），
--     中文「跟随最长」（4 em）在 19px 下也才 76px ⇒ 完全不受影响。
local MODE_TEXT_INSET = 12

--- 估宽工具（纯函数在 bg_state，见 `S.textWidthEm`；这里只是薄封装）。
--   拿不到就返回 0 ⇒ `buttonTextStyle` 会退回正文类（与改动前行为一致，安全）。
local function widthEm(s)
	if state == nil or state.textWidthEm == nil then return 0 end
	local ok, v = pcall(state.textWidthEm, s)
	if ok and type(v) == "number" then return v end
	return 0
end

--- 按可用宽度挑"字号类 + 精确字号"（三级策略）。
--   ① 正文类放得下 ⇒ 用正文类（**中文走这里 ⇒ 观感与旧版完全一致**）；
--   ② `annotation` 放得下 ⇒ 降一档（跟随 UI 字号设置）；
--   ③ 连 `annotation` 都放不下 ⇒ 用 `StyleSheet.fontSize` 精确到"刚好放得下"的档位。
--   ★ rev 81（用户两次截图）：英文档 `Follow selection`（7.25 em）塞进 118px 的
--     按钮里，17px 就要 123px ⇒ 出框；而中文当时是「最长轨道/站台」（5.7 em）
--     最坏 19px 也才 108px ⇒ 绰绰有余。"按标签自适应"正是要**英文自动缩小、中文不动**。
--     （rev 82 中文又改成「跟随最长」= 4 em，余量更宽松。）
--   ★ rev 82：第 3 参 `inset` 可由调用方覆盖（模式按钮用更大的 `MODE_TEXT_INSET`）。
--   返回 (fontClass, fontPxOrNil)：fontPx 非 nil 时由调用方写进 styleSheet。
local function buttonTextStyle(label, availPx, inset)
	if availPx <= 0 then return FONT_BODY, nil end
	local usable = availPx - (inset or BTN_TEXT_INSET)
	if usable <= 0 then return FONT_BODY, nil end
	local em = widthEm(label)
	if em <= 0 then return FONT_BODY, nil end        -- 量不出来 ⇒ 不折腾，跟设置走
	if em * FONT_PX_MAX <= usable then return FONT_BODY, nil end
	if em * FONT_PX_SMALL_MAX <= usable then return FONT_SMALL, nil end
	for _, px in ipairs(FONT_PX_FIT) do
		if em * px <= usable then return FONT_SMALL, px end
	end
	return FONT_SMALL, FONT_PX_FIT[#FONT_PX_FIT]
end

--- 一档字号的"有效像素"（越小越保守）。用于给**同一排**的按钮取统一字号。
local function fontRank(fontClass, fontPx)
	if fontPx then return fontPx end
	if fontClass == FONT_SMALL then return FONT_PX_SMALL_MAX end
	return FONT_PX_MAX
end

--- 从"有效像素"反推 (fontClass, fontPx)。
local function styleFromRank(rank)
	if rank >= FONT_PX_MAX then return FONT_BODY, nil end
	if rank >= FONT_PX_SMALL_MAX then return FONT_SMALL, nil end
	return FONT_SMALL, rank
end

--- 一排里多颗按钮**共用同一个字号**：取所有标签里最保守的那档。
--   ★ rev 82：`Follow longest`（6.4 em）自己够 16px，`Follow selection`（7.25 em）
--     只够 14px —— 同一排一左一右差 2px 会很扎眼 ⇒ 统一取更小的那档。
--   中文档两个标签都是 4 em ⇒ rank = 19 ⇒ 仍是正文类，观感与旧版一致。
local function sharedButtonStyle(labels, availPx, inset)
	local rank = math.huge
	for i = 1, #labels do
		local c, p = buttonTextStyle(labels[i], availPx, inset)
		local r = fontRank(c, p)
		if r < rank then rank = r end
	end
	return styleFromRank(rank)
end

--- 折行工具（纯函数在 bg_state，见 `S.wrapTextEm`；这里只是薄封装）。
--   拿不到纯函数就原样返回一行 —— 也就是"不折行"的旧行为，安全回落。
local function wrapLines(s, maxEm, maxLines)
	if state ~= nil and state.wrapTextEm ~= nil then
		local ok, lines = pcall(state.wrapTextEm, s, maxEm, maxLines)
		if ok and type(lines) == "table" and #lines > 0 then return lines end
	end
	return { tostring(s or "") }
end

--- StyleSheet 只建一次（窗口每帧渲染，不能每帧 new 一个 StyleSheet）。
--   返回 StyleSheet 对象；`styleutil` 不可用时返回 nil（调用方回落成无尺寸）。
--   · `pad0` = 清掉控件内边距（按钮用；见顶部【2】）。
--
--   ★★ 为什么这里**没有** textAlignment（rev 63 试过，玩家反馈"还是没居中"）★★
--   rev 63 的做法是 `sheet.textAlignment = api.type.Vec2f.new(0.5,0.5)`（makeStyle 之后手工塞）。
--   实测无效。原因：`styleutil.makeStyle`（`gui/main/styleutil.tl`）返回的是 C++ 的
--   `api.gui.StyleSheet` userdata，且**只被显式赋过** size/padding 这类字段；
--   `textAlignment` 在官方代码里**只出现在 `.css.lua` 的类规则**中
--   （`builtin.css.lua:1363` 的 `CheckBox TextView`、`blueprint_demo` 的
--    `TextView!blueprint-manager-count`），**没有一处在 makeStyle 之后手工塞**
--   ⇒ 对 userdata 的这个赋值被 pcall 静默吞掉了。
--   ⇒ 正解见 `plainText()`：**别给按钮里的 TextView 显式尺寸**。
local styleCache = {}
local function sizedStyle(w, h, pad0, fontPx)
	-- 缓存键必须带上 fontPx：同一个 (w, h) 可能有两种字号（英文档按钮要缩字）。
	local key = tostring(w) .. "x" .. tostring(h) .. (pad0 and "p" or "") ..
		(fontPx and ("@" .. tostring(fontPx)) or "")
	local cached = styleCache[key]
	if cached == nil then
		local spec = { size = { w, h } }
		-- ★ rev 81：需要"比 annotation 还小"时，直接把像素字号写进 StyleSheet。
		--   `styleutil.makeStyle` 显式支持 `styleTable.fontSize`
		--   （该文件里 `if styleTable.fontSize then style.fontSize = ...`）。
		if fontPx then spec.fontSize = fontPx end
		local ok, made = pcall(styleutil.makeStyle, spec)
		cached = (ok and made ~= nil) and made or false
		-- ★ 清掉内边距：按钮的 CSS 默认 padding 是 8/8，比我们给的行高还高，
		--   留着就会把文字上下切掉。全 0 也规避了 Vec4f 分量顺序的歧义。
		if cached and pad0 then
			pcall(function() cached.padding = api.type.Vec4f.new(0, 0, 0, 0) end)
		end
		styleCache[key] = cached
	end
	return cached or nil
end

--- 只带**字号**、不带尺寸的 StyleSheet —— 专供按钮里的 `plainText`。
--
--   ★★ rev 83：这是"按钮缩字号从来没生效"的补丁 ★★
--   病因：`buttonTextStyle` 算出来的 (fontClass, fontPx) 一直被 `layoutMeta` 写进
--   **按钮自己**的 meta（class / styleSheet），但按钮里的文字是**子节点**
--   `plainText()` 渲染的 —— 而它把 class **硬编码**成 `FONT_BODY`、也不带任何
--   styleSheet ⇒ 子节点根本看不见父节点上的字号 ⇒ 英文按钮从头到尾都是正文类
--   （用户连提三次"还是显示不全"，就是这个原因）。
--   ⚠️ 只给 `fontSize`、**绝不给 `size`** —— 给尺寸会破坏 rev 64 好不容易做成的
--      文字居中（子节点盒子会铺满按钮、文字退回左对齐，见 `plainText` 上方说明）。
local function fontOnlyStyle(fontPx)
	local key = "@font" .. tostring(fontPx)
	local cached = styleCache[key]
	if cached == nil then
		local ok, made = pcall(styleutil.makeStyle, { fontSize = fontPx })
		cached = (ok and made ~= nil) and made or false
		styleCache[key] = cached
	end
	return cached or nil
end

--- meta 片段：尺寸 + 字号类（+ 可选 localKey / 追加类 / 内边距清零 / 换字号类）。
--   ★ rev 80/81：第 6 参 `fontClass` 换字号类、第 7 参 `fontPx` 写精确像素字号
--     （都来自 `buttonTextStyle`；其它调用点不传 ⇒ 行为与改动前完全一致）。
--     缺省 = `FONT_BODY`（与改动前完全一致）。
--
--   ★★ rev 87 订正（**别再误判一次**）★★
--     第 3 参 `key` 是 **`meta.localKey`**（节点身份键，引擎只拿它做缓存/重建判定），
--     **不是 CSS 类名** ⇒ 里面的点号完全合法，本文件里所有 `"ase.kind.*"` /
--     `"ase.lenmode.*"` / `"ase.asset.*"` / `"ase.widen.*"` 都属于这一类，**不要改成连字符**。
--     第 4 参 `extraClass` 才是 CSS 类（进 `meta.class`），它必须**只含字母/数字/连字符**：
--       `gui/main/stylesheetutil.lua` 用 `level:gmatch("![%a%d%-]+")` 抓类名 ⇒ 带点会被截断
--       （rev 87 的滑块就是这么坏的：`ase.widen.slider` 被截成 `ase`）。
--     现存的两个 extraClass 值 `"primary"` / `"secondary"` 都是引擎自带的类，安全。
local function layoutMeta(w, h, key, extraClass, pad0, fontClass, fontPx)
	local meta = {}
	local s = sizedStyle(w, h, pad0, fontPx)
	if s then meta.styleSheet = s end
	local base = fontClass or FONT_BODY
	meta.class = extraClass and (base .. ", " .. extraClass) or base
	if key then meta.localKey = key end
	return meta
end

--- 定高/定宽间隔（BoxLayout 没有 spacing 参数，只能垫一个不可见、不吃鼠标的 Component）。
local function spacer(w, h)
	local meta = {}
	local s = sizedStyle(w, h)
	if s then meta.styleSheet = s end
	meta.mouseTransparent = true
	return builtin.Component{ meta = meta, layout = builtin.BoxLayout{ children = {} } }
end

--- 纯文本（尺寸 + 字号类必填；text 绝不为 nil）。
--   ★ 高度给足即可：TextView 的文字在自己的盒子里**垂直居中**，
--     所以标签高度直接给行高 RH 就能和右侧控件对齐（rev 62 实测）。
local function text(value, w, h, key, extraClass)
	return builtin.TextView{
		meta = layoutMeta(w or W, h or RH, key, extraClass, false),
		text = value or "",
	}
end

--- 纯文本，**刻意不给显式尺寸** —— 只给字号类。
--
--   ★★ 这是"按钮里的文字居中"的正确做法（rev 64）★★
--   依据 = 官方示例 `blueprint_demo`（mod.io 6416877）`content/blueprint/ui.lua`：
--     其 `ui.textButton` / `ui.managerButton` 的 content 就是
--       `builtin.TextView{ text = label, meta = { class = "font-scale-annotation" } }`
--     —— **没有 styleSheet、没有 size**。
--   机制：`builtin.css.lua:178` 有 `Button::Layout > * { gravity = {0.5,0.5} }`，
--   它居中的是**子节点那个盒子**。rev 63 给子节点设了"整按钮宽"的显式尺寸
--   ⇒ 盒子铺满按钮、文字在盒内左对齐 ⇒ 看起来没居中。
--   把尺寸去掉后，子节点按**文字自然宽**收缩，再被 gravity 居中 ⇒ 真正的居中。
--   ⚠️ 所以千万不要给这个 TextView 加 styleSheet.size（那是 rev 63 的错）。
--
--   ★★ rev 83：新增 `fontClass` / `fontPx` 两个参数（都来自 `buttonTextStyle`）★★
--   字号必须落在**子节点**上才有效（父节点上的字号子节点看不见）。
--   · `fontClass`（第 3 参）：换掉字号类（正文 → annotation）；
--   · `fontPx`（第 4 参）：再小就直接写 `StyleSheet.fontSize`（只含字号、无尺寸）。
--   不传时行为与改动前**完全一致**（正文类、无 styleSheet）。
local function plainText(value, extraClass, fontClass, fontPx)
	local base = fontClass or FONT_BODY
	local meta = { class = extraClass and (base .. ", " .. extraClass) or base }
	if fontPx then
		local s = fontOnlyStyle(fontPx)
		if s then meta.styleSheet = s end
	end
	return builtin.TextView{
		meta = meta,
		text = value or "",
	}
end

--- 带**显式尺寸**的盒子（规矩 2 也适用于容器）。
--   ⚠️ 纯 BoxLayout 依赖"自然尺寸"推算，而我们的 mod 没有样式表兜底 ——
--      一旦某一层的自然尺寸算成 0，子节点就会挤成一团。
--      ⇒ 凡是容器都给死尺寸，整棵树自上而下全部定死，不依赖任何推算。
local function sizedBox(orientation, w, h, children)
	local meta = {}
	local s = sizedStyle(w, h)
	if s then meta.styleSheet = s end
	return builtin.BoxLayout{ meta = meta, orientation = orientation, children = children }
end

-- 整个内容列的总宽 / 总高（全部显式，供容器与窗口用）
local CONTENT_W = SIDE + COL + CGAP + CTRL + SIDE
-- rev 71：新增「长度建造模式」按钮行 + 说明文字行（各占 RH + VGAP）
--   ★ rev 80：最后一行（说明文字）的高可能变成两行 ⇒ 窗口 recipe 里按实测行数
--     把它从 RH 换成 explainH（`content = sizedBox(V, …, CONTENT_H - RH + explainH, rows)`）。
local CONTENT_H = TOP + RH + VGAP + RH + VGAP + RH + VGAP + RH + TOP

--- 说明文字的**单行**高度与最多行数。
--   行盒 ≈ 字号 × 1.2 ⇒ 大字号档 19px 时约 23px，取 23 留一点余量；
--   两行 = 46 > RH(40)，所以两行时必须把行高抬到 46，否则会被切。
--   ★ rev 81：上限由 2 提到 3 —— 新的英文模式一说明
--     `Follow the longest track and platform of the station`（≈24 em）在
--     244px 里要两行，留一行余量以防不同字号设置下折成三行。
--     窗口高度按**实测行数**算（`explainH`），实际只占两行时不会多占高度。
local EXPLAIN_LINE_H = 23
local EXPLAIN_MAX_LINES = 3

-- ===== 控件 ==================================================================

--- 「插入类型」按钮。选中态用原版全局类 `primary` / 未选中 `secondary`
--   （`blueprint_demo/ui.lua` 的 managerButton 同款做法）。
--   ★ 尺寸固定 BTN×BTN_H（不再各占控件列一半 —— 玩家反馈"按钮太大"）；
--   ★ 内边距清零：留 8/8 的话内容区只有 20px，正好顶在行盒上会切字（见顶部【2】）。
--   ★ 标签**居中**（rev 64）：内容用 `plainText()` —— **不给尺寸**，
--     让子节点盒子收缩到文字宽度，再由 `Button::Layout > * { gravity = {0.5,0.5} }` 居中。
--     （rev 63 用 textAlignment 无效，原因见 sizedStyle 上方的说明。）
local function kindButton(kind, label, width)
	local selected = (state.kind == kind)
	local fontClass, fontPx = buttonTextStyle(label, width)
	return builtin.Button{
		meta = layoutMeta(width, BTN_H, "ase.kind." .. kind,
			selected and "primary" or "secondary", true, fontClass, fontPx),
		-- ★ rev 83：字号**必须传给子节点**（按钮自身上的字号文字看不见）。
		content = plainText(label, nil, fontClass, fontPx),
		onClick = function()
			local ok, err = pcall(state.setKind, kind)
			if not ok then log("窗口：切换类型异常（已吞）: " .. tostring(err)) end
		end,
	}
end

--- 「长度模式」按钮（2026-10-13 用户需求，rev 71）。
--   与 kindButton 同款：primary = 选中 / secondary = 未选中。
--   ★ rev 81：字号按标签自适应 —— 英文 `Follow selection` 比中文长一倍，
--     正文类下会出框（用户两次截图），见 `buttonTextStyle`（三级：正文 →
--     annotation → StyleSheet.fontSize 精确档）。
--   ★ rev 82：改用 `MODE_TEXT_INSET`（比类型按钮更保守）—— 英文档再降一档，
--     连估算误差的余量都留出来（用户第 3 次反馈"还是有点显示不全"）。
--     并且两颗按钮的字号由 `sharedButtonStyle` **统一**（调用处传入），
--     不会出现一左一右字号不同。
--   点击顺带盖 GUI 心跳（玩家正在操作窗口 ⇒ 别让"心跳过期"把窗口收走）。
local function modeButton(mode, label, width, fontClass, fontPx)
	local current = ((tonumber(state.lengthMode) or 1) == mode)
	if fontClass == nil then
		fontClass, fontPx = buttonTextStyle(label, width, MODE_TEXT_INSET)
	end
	return builtin.Button{
		meta = layoutMeta(width, BTN_H, "ase.lenmode." .. tostring(mode),
			current and "primary" or "secondary", true, fontClass, fontPx),
		-- ★ rev 83：字号**必须传给子节点**（按钮自身上的字号文字看不见）——
		--   这正是"英文按钮缩字号一直没生效"的根因。
		content = plainText(label, nil, fontClass, fontPx),
		onClick = function()
			if state ~= nil and state.noteGuiTick ~= nil then pcall(state.noteGuiTick) end
			local ok, err = pcall(state.setLengthMode, mode)
			if not ok then log("窗口：切换长度模式异常（已吞）: " .. tostring(err)) end
		end,
	}
end

--- 「长度建造模式」下方的解释文字（rev 71；★ rev 74 恢复随工具变前缀）。
--   用户澄清：**"插入和替换的字样本来就要随工具不同而改变"** —— rev 73 撤错了。
--   rev 72 用户真正不满的只是文案内容被改坏（"选中的列"），内容已在 strings.json
--   改回"选中的轨道或站台"。取键规则 = bg_state.lengthModeExplainKey（模式 × 工具）。
local function lenExplainText(tool)
	local key = nil
	if state ~= nil and state.lengthModeExplainKey ~= nil then
		local okK, k = pcall(state.lengthModeExplainKey, tool)
		if okK and type(k) == "string" then key = k end
	end
	if key == nil then
		key = ((tonumber(state.lengthMode) == 2) and "ase_len_desc2" or "ase_len_desc1")
	end
	local s = tr(key)
	if s ~= key then return s end
	return ""
end

--- 资产下拉。`list` = { {path=, label=} }；`pick(i)` 回调。
--   ★ items 保证非空（列表空时补一项占位），value 保证在 items 范围内 —— 空 items /
--     越界 value 都可能让引擎的下拉控件拿不到选中项。
--   ★ 下拉框本体高度必须 ≥ 内边距 2×8 + 行盒 ~20（`ComboBox::DisplayEntry` 的 CSS 是
--     `padding = {8,12,8,12}`）⇒ 给足 RH（40），否则选中项文字被上下切掉（rev 62-2）。
--   ★ 而**条目内容**（ComboBoxItem.content）是放在那个内边距**里面**的 ⇒
--     它的高度要按内容区算 = RH - 2×8 = 24。
--     给 40 会溢出内容区（照样被切），给 24 则不管对齐方式如何都正好放得下。
--     副作用：弹出列表每项高度 ≈ 24 + 16 = 40（rev 61 是 28 + 16 = 44）—— 与玩家
--     认可的"行距没问题"基本一致，不会显得松散。
local ITEM_H = RH - 16

local function assetCombo(list, current, pick, width)
	-- ★ rev 72（用户需求 6：下拉框超出范围）：条目内容的宽度必须给
	--   `width - 24` —— ComboBox::DisplayEntry 的 CSS 内边距是左右各 12
	--   （`builtin.css.lua:501`，顺序 = 上/右/下/左 ⇒ 左右各 12）。
	--   以前条目内容给整宽 244 ⇒ 弹出列表 = 244 + 24 = 268，比下拉框本体宽出
	--   24px，向右溢出窗口、滚动条被裁掉一截。内容收窄后弹出列表宽 = 本体宽。
	local ITEM_W = width - 24
	local items = {}
	for i, item in ipairs(list) do
		items[i] = builtin.ComboBoxItem{
			value = i,
			content = text(item.label or item.path or ("#" .. tostring(i)), ITEM_W, ITEM_H),
		}
	end
	local value = current
	if #items == 0 then
		items[1] = builtin.ComboBoxItem{ value = 1, content = text(tr("ase_none"), ITEM_W, ITEM_H) }
		value = 1
	elseif value == nil or value < 1 or value > #items then
		value = 1
	end
	return builtin.ComboBox{
		-- localKey 带类型：切换轨道/站台时引擎会重建下拉，不会错误沿用上一个的内部状态。
		meta = layoutMeta(width, RH, "ase.asset." .. tostring(state.kind)),
		value = value,
		items = items,
		onValueChange = function(v)
			-- ★ GUI 心跳（rev 70）：用户正在操作窗口 ⇒ 别让"心跳过期"把窗口收走
			if state ~= nil and state.noteGuiTick ~= nil then pcall(state.noteGuiTick) end
			local ok, err = pcall(pick, tonumber(v))
			if not ok then log("窗口：下拉回调异常（已吞）: " .. tostring(err)) end
		end,
	}
end

-- ===== 窗口 ==================================================================

--- 雨棚下拉（rev 96，用户需求 1/3）。
--   数据 = `state.roofItems()`：第 1 项固定「无雨棚」，其后是按当前年代过滤后的候选。
--   · 候选为空时**整行不渲染**（用户需求 2）⇒ 货运站台、没有对应模块的站台都自动隐藏；
--   · 复用 assetCombo 的两条尺寸规矩（本体 RH、条目内容 width-24），不另造一套。
local function roofCombo(width)
	local ITEM_W = width - 24
	local list = {}
	if state ~= nil and state.roofItems ~= nil then
		local ok, v = pcall(state.roofItems)
		if ok and type(v) == "table" then list = v end
	end
	local items = {}
	for i, it in ipairs(list) do
		local label = it.label
		if label == nil and it.labelKey ~= nil then label = tr(it.labelKey) end
		items[i] = builtin.ComboBoxItem{
			value = i,
			content = text(label or ("#" .. tostring(i)), ITEM_W, ITEM_H),
		}
	end
	if #items == 0 then
		items[1] = builtin.ComboBoxItem{ value = 1, content = text(tr("ase_roof_none"), ITEM_W, ITEM_H) }
	end
	local value = 1
	if state ~= nil then value = tonumber(state.roofIdx) or 1 end
	if value < 1 or value > #items then value = 1 end
	-- localKey 带**站台种类**：客运↔货运切换时引擎会重建下拉，不会错误沿用上一个的
	-- 内部状态（与 assetCombo 的 `"ase.asset." .. state.kind` 同一原因）。
	local kind = "none"
	if state ~= nil and state.stationKind ~= nil then
		local okK, v = pcall(state.stationKind)
		if okK and type(v) == "string" then kind = v end
	end
	return builtin.ComboBox{
		meta = layoutMeta(width, RH, "ase.roof." .. tostring(kind)),
		value = value,
		items = items,
		onValueChange = function(v)
			if state ~= nil and state.noteGuiTick ~= nil then pcall(state.noteGuiTick) end
			local ok, err = pcall(state.setRoofIndex, tonumber(v))
			if not ok then log("窗口：雨棚下拉异常（已吞）: " .. tostring(err)) end
		end,
	}
end

--- ★ rev 86：宽度上限的滑动条（用户需求 3：滑动条，从 25-99，step=5，默认 40）。
--   ★★ 控件约定：`builtin.Slider` 的 `value / min / max` 全都是**档位下标（1-based）**，
--      不是数值本身 —— 取证 gui/main/script_param_util.tl:312-331：
--        `value = getIndex1OfValue(...)`、`min = 1`、`max = getNumChoices(...)`、
--        `onValueChange = function(index) local value = getValueOfIndex1(..., index) end`
--      ⇒ 档位表由 `bg_state.widenSteps` 单一提供（25,30,…,95,99 共 16 档），
--        下标↔宽度的换算走 `bg_state.widenIndex` / `widenFromIndex`（纯函数，有单测）。
--   ★ `pageStep = 1`：键盘/手柄翻页一档一格（与 step 一致，不会跳过中间档）。
local function widenSlider(width)
	local value = 1
	if state ~= nil and state.widenIndex ~= nil then
		local ok, v = pcall(state.widenIndex, state.widenWidth)
		if ok and type(v) == "number" then value = v end
	end
	local maxIdx = 16
	if state ~= nil and type(state.widenSteps) == "table" and #state.widenSteps > 0 then
		maxIdx = #state.widenSteps
	end
	return builtin.Slider{
		-- localKey 稳定（同一种控件只此一个）⇒ 引擎重建时不会错误沿用别的控件的内部状态。
		--
		-- ★★ rev 87：滑块尺寸**必须由我们自己的 CSS 类**给（实测根因，2026-10-15）：
		--   `builtin.lua:68-70` 的 Slider recipe 会
		--       react.setStyleClasses(sliderParams.horizontal and "horizontal" or "vertical")
		--   —— 它把样式类**整个覆盖**（`react.lua:771`），所以我们写在 `meta.class` 上的
		--   类名不参与尺寸决策；而 CSS（`gui/main/builtin.css.lua:1704-1711`）里
		--       Slider!horizontal ⇒ {-1, 16}      Slider!vertical ⇒ {16, -1}
		--   ⇒ 滑块被压成 16px 宽的一条，玩家看到的是"一个小圆点"（用户截图）。
		--   ★ 正解是订阅 mod 6415575 的实证做法：**注册自己的 CSS 类并显式给 size**
		--     （`content/range_panel.css.lua`：`add("Slider!marangg-cargo-range-slider", {size={440,28}})`）
		--     ⇒ 我们的类在 `content/bg_editor/bg_ui.css.lua` 里定义。
		--   ⚠️ 类名只能含字母/数字/连字符（`stylesheetutil.lua` 用 `![%a%d%-]+` 解析，
		--      带点的旧名 `ase.widen.slider` 会被截成 `ase` = 完全没生效）。
		meta = { class = "ase-widen-slider", styleSheet = sizedStyle(width or WIDEN_SLIDER_W, SLIDER_H) },
		-- 选横向滑槽贴图（`Slider!horizontal` 的 groove_horizontal.tga）；
		-- 尺寸由上面的 CSS 类兜住，两者互不冲突。
		horizontal = true,
		value = value,
		min = 1,
		max = maxIdx,
		step = 1,
		pageStep = 1,
		onValueChange = function(index)
			-- ★ GUI 心跳（rev 70）：玩家正在操作窗口 ⇒ 别让"心跳过期"把窗口收走
			if state ~= nil and state.noteGuiTick ~= nil then pcall(state.noteGuiTick) end
			local w = nil
			if state ~= nil and state.widenFromIndex ~= nil then
				local ok, v = pcall(state.widenFromIndex, index)
				if ok then w = v end
			end
			if w == nil then
				log("窗口：滑动条档位换算失败（已吞）: index=" .. tostring(index))
				return
			end
			local ok2, err = pcall(state.setWidenWidth, w)
			if not ok2 then log("窗口：设置宽度上限异常（已吞）: " .. tostring(err)) end
		end,
	}
end

--- 插件每帧算出的"此刻手持哪个工具"（"insert" / "replace" / nil）。
--   ★ 窗口 recipe 读这个缓存 ⇒ 标题与窗口的开关判据**完全同源**，不会出现
--     "窗口因为 insert 而打开、标题却写着替换"的错位。
--   ⚠️ 只有"当前生效的那个 handler"会写它（rev 64 起），所以不会出现两个 handler
--      在同一帧里写不同值的争斗。
local cachedTool = nil

--- ★ rev 79.2：镜像「此刻**应该**显示参数窗口」= 手持 `insert`/`replace` 且世界侧证据不是 `remove`。
--   由窗口插件的 onStep 每步更新（与 ④ 处的 `wantTool` 同一个判据，单一来源）。
--   **用途**：窗口的 `onClose` 需要它来区分"谁在关窗"。见下面 onClose 的长注释：
--   引擎在**我们自己** `removeAllWindows` 收窗时也会回调 `onClose` ——
--   若把这种回调当作"玩家想关分页"，切到移除工具就会把整个建造分页一起关掉
--   （用户实测日志：`右键关闭请求（来源=window-onClose，tool=remove）`）。
local wantsParamsWindow = false

-- ===== ★★ rev 79：右键关闭的"统一入口" + 真凶修正 ★★ ======================
--
-- 【rev 72~78 为什么全都没用（2026-10-13 用游戏 stdout.txt 取证）】
--   用户实测日志里**一条 `[ASE] 右键（IA_MENU_BACK）handler 触发` 都没有** ——
--   说明挂在插件（`AseWindowBootstrap`）上的 `react.useInputAction` **从未被引擎派发**。
--   取证对照（游戏自带 GUI，gui.zip 里可读）：
--     · `gui/main/callout_react_util.tl:13-41`（ToggleButtonCalloutContentWrapper）与
--       `gui/main/popover_react_util.tl:7-20`（PopoverWindowContent）——
--       两者都要 `react.useSelfRef()` + **`react.onMount(function() ref:get():focus() end)`**
--       才敢注册 IA，而且 popover 的节点还带 `meta = { forceFocusable = true }`。
--     · 反过来 `gui/construction/construction.tl:2557` 的 `ConstructionCategory`
--       不 focus，但它是**建造菜单窗口自己的子树**（窗口本身就持有焦点）。
--   ⇒ 输入动作是按"**焦点链**"派发的：**没有焦点 = 没有派发**。
--     我们的插件节点是一个 `builtin.FloatingLayout{ children = {} }`
--     （零尺寸、不可聚焦、永不 focus）⇒ 注册上去的 handler 是**死代码**。
--   ⇒ 修法 = 把 handler 搬进一个**真正在窗口里、并且自己抢焦点**的节点
--     （见下面的 `AseBackCapture`，照抄 callout / popover 的官方写法）。
--
-- 【为什么"关闭分页"必须由我们自己做】
--   `IA_MENU_BACK` 与 `IA_CLOSE_TOPMOST_WINDOW` **绑定同一批按键**
--   （`local/settings_keys_v3.lua`：Escape / 鼠标右键 / 手柄 B；见
--    `gui/main/callout_react_util.tl:19` 的原话："action IA_CLOSE_TOPMOST_WINDOW
--    blocks the IA_MENU_BACK since it uses the same key bindings"）。
--   我们的窗口是 `moveSingletonWindowToFront` 过的最上层窗口 ⇒ 右键先被它接住；
--   只要我们不自己处理，建造菜单自己的 `params.quit`（`construction.tl:2557`）
--   就永远收不到这次右键 ⇒ **分页关不掉**（这正是用户报的现象）。
--   ⇒ 我们照原版 `ConstructionListWindow.quit()`（`construction.tl:4988-5002`）的
--     同款动作把分页收掉：转发 `closeConstructionWindow` 事件（= 弹工具栈 + 隐藏菜单）。

--- 右键关闭的**待确认时刻**（`nowSeconds()`）。见下面 `requestClose` 的说明。
local pendingCloseAt = nil
--- 复核延迟：避免和原版事件链抢同一帧（正常路径先跑完）。
local CLOSE_VERIFY_DELAY = 0.25

--- 请求"关闭建造菜单分页"（右键 / Esc 的统一落点，**幂等**，可被多条路径反复调用）。
--   ① 记 `pendingCloseAt` ⇒ 窗口插件的 onStep 会在 CLOSE_VERIFY_DELAY 之后复核
--      "菜单到底关了没有"，没关就用原版 quit() 的同款动作兜底（见 onStep 里的复核段）。
--   ② 转发原版 `closeConstructionWindow` 事件 = `ConstructionListWindow` 的 `quit()`：
--      正常路径下它会弹掉建造工具栈 + 隐藏建造窗口，观感与原版"右键关菜单"完全一致。
--   ③ 置 `windowDismissed` 防插件在菜单收起的同一瞬把窗口 add 回来（闪一下）。
--- ⚠️ 必须是 `local`：mod 沙盒禁止全局函数（Mod Hub 校验会报
---   "Global variable in mod"）—— 见 tools/check_globals.py。
local function requestClose(why)
	-- ⚠️ 闸门：只有"此刻确实手持我们的工具"才算"玩家想关分页"。
	--   否则会踩到这条回归：插件自己收窗口（工具被换下 ⇒ cachedTool==nil）时，
	--   引擎若顺带回调了窗口的 onClose，我们就会去 fire constructionMenuQuit
	--   ⇒ **把整个建造菜单误关**。这一闸门就是防它。
	if cachedTool == nil then
		log("[ASE] 右键关闭请求（来源=" .. tostring(why) .. "）忽略：此刻未手持我们的工具")
		return false
	end
	log("[ASE] 右键关闭请求（来源=" .. tostring(why) .. "，tool=" .. tostring(cachedTool) .. "）")
	state.windowDismissed = true
	pendingCloseAt = nowSeconds()
	local ok, err = pcall(function() api.gui.fireReactEvent("closeConstructionWindow", {}) end)
	if not ok then
		log("[ASE] 右键关闭：closeConstructionWindow 事件转发失败（已吞）: " .. tostring(err))
	end
	return true
end

--- ★ rev 79：**窗口内的右键捕获节点** —— 插件注册 IA 无效的解药（见上）。
--   照抄官方写法（`gui/main/popover_react_util.tl:7-20` 最贴近本场景：
--   同样是"recipe 当窗口内容 + 自己抢焦点 + 吃 IA_MENU_BACK"）：
--     · `react.useSelfRef()` + `react.onMount(focus)`（**焦点是派发的前提**）；
--     · `IA_CLOSE_TOPMOST_WINDOW` 用 `iaForward` 转给本节点的 `IA_MENU_BACK`
--       —— 两个动作同键位，不转发的话会被"最上层窗口"那条路吃掉。
--
--   ⚠️⚠️ rev 79.1 修掉一个**必崩**的错（用户截图：点车站编辑器分页弹
--   「Reload UI / Back to Main Menu」+ `Error message: Recipe child must be a layout`
--   + `recipe='AseBackCapture'`）：
--     **注册 recipe 的返回值只能是 layout**。rev 79.0 返回的是
--     `builtin.Component{...}` ⇒ 引擎展开这个 recipe 节点时判定结果不是 layout ⇒ 抛异常。
--   证据（引擎源码，gui.zip 内可读，已抽到 docs/_引擎源码取证/）：
--     · `react.lua:352-378` 的 `resultOriginal` → `ctx:setResult(result)`
--       （`react.lua:291`），recipe 节点的展开结果被放在"layout 槽位"里；
--     · `builtin.lua:11` 的 `builtin.Component` 展开后是 `{ layout }`（一个**子节点列表**），
--       不是 layout 本身；
--     · 官方两个同款 recipe 的返回值**都是 `builtin.BoxLayout{...}`**
--       （`callout_react_util.tl:13-41`、`popover_react_util.tl:7-20`）。
--   ⇒ 现在完全按 popover 来：
--      · 本体返回 `builtin.BoxLayout{ children = {} }`（零尺寸 layout）；
--      · `forceFocusable` 走 **meta**（`Meta.forceFocusable` = `react.d.tl:105`
--        / `builtin.d.tl:639`），由**调用处**传：`react.lua:364-371` 会把 meta 里的
--        非 class/localKey 键包成 `builtin.WithComponentParams{ forceFocusable = true,
--        item = <本节点> }` —— 这正是 popover 里 `meta = { forceFocusable = true }`
--        的机制。
--   ⚠️ 零尺寸、无子节点 ⇒ 不占布局、不吃鼠标，窗口观感零变化。
local AseBackCapture = react.RegisterRecipe("AseBackCapture", function(_params)
	local selfRef = react.useSelfRef()

	--- 只在"此刻确实手持我们的某个工具（= 窗口该显示）"时接管，其余时刻照常落穿给原版。
	local function backEnabled()
		if cachedTool == nil then return false end
		local gamepad = false
		pcall(function()
			gamepad = (api.util.getInputMode() == api.type["enum"].InputMode.Gamepad)
		end)
		return not gamepad
	end

	react.useInputAction("IA_MENU_BACK", react.iaHandler(function()
		requestClose("IA_MENU_BACK")
	end, backEnabled))
	react.useInputAction("IA_CLOSE_TOPMOST_WINDOW", react.iaForward(selfRef, "IA_MENU_BACK"))

	react.onMount(function()
		local ok, err = pcall(function() selfRef:get():focus() end)
		if not ok then log("[ASE] 右键捕获节点：focus() 失败（已吞）: " .. tostring(err)) end
	end)

	-- ⚠️ 必须是 **layout**（见上）。零尺寸、无子节点。
	return builtin.BoxLayout{ children = {} }
end)

--- 当前手持的工具（读插件缓存）。拿不到返回 nil。
--   判据见 bg_state 里的长注释：鼠标模式下 `params.isActive` 对两条目同时为真，
--   只能靠"条目是否还在渲染" + "世界侧证据"来区分。
local function currentTool()
	return cachedTool
end

--- 用 `state` 上的一个纯函数把工具槽翻译成翻译键；任何异常都回落到 fallback。
local function keyFromState(fnName, tool, fallback)
	if state == nil or state[fnName] == nil then return fallback end
	local ok, key = pcall(function() return state[fnName](tool) end)
	if ok and type(key) == "string" then return key end
	return fallback
end

local AseEditorWindow = react.RegisterWrapperRecipe("AseEditorWindow", builtin.Window,
	function(_params)
		-- 订阅共享状态的 rev：任何控件改动 / 工具切换（noteToolInUse 会 touch）都会 +1
		-- ⇒ 重渲染。useStepState 内部按值比较，值没变不会重渲染 ⇒ 不会每帧重画。
		--
		-- ★ rev 85（用户反馈"年份推进后下拉框不更新"）：
		--   光订阅 `rev` 不够 —— `rev` 只在玩家操作时 +1，而**游戏年份会随时间自己推进**，
		--   新站台/轨道被解锁时下拉却纹丝不动。
		--   ⇒ 把 `state.assetEpoch()` 一起塞进订阅值：开了年份筛选时它 = 当前年份，
		--     年份一变就换值 ⇒ 引擎重渲染本窗口 ⇒ 渲染时 `state.ensureAssets` 会带着
		--     新年份重新筛一遍（重筛路径见 bg_state，**不会**触发昂贵的重新枚举）。
		--   · 没开年份筛选 ⇒ 恒为 0 ⇒ 行为与旧版完全一致（不会有任何多余重渲染）。
		--   ⚠️ 必须包一层闭包：`useStepState` 会把"上一次的值"作为第一个参数传进来，
		--     直接传 `state.assetEpoch` 会把它当成 `force` ⇒ 节流失效。
		engine_react_util.useStepState(function()
			local epoch = 0
			if state.assetEpoch ~= nil then
				local ok, v = pcall(state.assetEpoch)
				if ok and type(v) == "number" then epoch = v end
			end
			return tostring(state.rev) .. "/" .. tostring(epoch)
		end)

		-- ★ rev 73（用户反馈"右键无法关闭分页"）：撤销 rev 72 的转发 hack。
		--   真正的病根在下面 `inputActionBubbleUpFilter` 的 allowOnly 白名单：
		--   里面没有 IA_MENU_BACK ⇒ 右键动作被我们窗口**吞掉**，落不到建造菜单
		--   自己的 quit 处理器（construction.tl:2557 ConstructionCategory）上。
		--   原版语义（construction_react_util.tl:1436 注释）：鼠标模式下工具动作
		--   **不**接 IA_MENU_BACK，让它"fall-through so it will close the
		--   construction window"；原版悬浮窗口（manager_window.tl:8226）的
		--   allowOnly 白名单里就带 IA_MENU_BACK。
		--
		-- ★★ rev 76（实测定稿）：右键 handler **不再挂在本窗口 wrapper 里**。
		--   rev 74 曾在这里挂 handler，实测（2026-10-13）：替换工具下能关、
		--   插入工具下不能 —— 唯一说得通的差异是**本窗口的挂载状态**：
		--   handler 随窗口挂载而存在，窗口一旦处于 dismissed / 未挂载
		--   （例如上一轮被 Esc 关过），插入工具下就没人接右键。
		--   ⇒ handler 挪到下面的**常驻插件** AseWindowBootstrap（始终挂载、
		--     与窗口可见性解耦），本 wrapper 只保留白名单放行。

		local okEnum, errEnum = pcall(state.ensureAssets)
		if not okEnum then log("窗口：素材枚举异常（已吞）: " .. tostring(errEnum)) end

		-- ★ rev 96：雨棚候选（依赖上面刚枚举出来的站台列表）。
		--   幂等 + 内部按「站台种类|年份」缓存 ⇒ 每帧调也只是一次字符串比较。
		if state.ensureRoofs ~= nil then
			local okRoof, errRoof = pcall(state.ensureRoofs)
			if not okRoof then log("窗口：雨棚候选枚举异常（已吞）: " .. tostring(errRoof)) end
		end
		local showRoof = false
		if state.roofVisible ~= nil then
			local okVis, vis = pcall(state.roofVisible)
			if okVis then showRoof = (vis == true) end
		end

		local isPlatform = (state.kind == "platform")
		local list = isPlatform and state.platforms or state.tracks
		local current = isPlatform and state.platformIdx or state.trackIdx
		local labelKey = isPlatform and "ase_platform_name" or "ase_track_name"

		local tool = currentTool()

		-- ★★ rev 86：窗口内容随工具变（用户需求）★★
		--   · 插入 / 替换：类型按钮 + 资产下拉 + 长度模式按钮 + 模式说明（原样）
		--   · 替换（单模块）：**去掉长度模式**（用户需求 3「内容在替换工具设置窗口基础上，
		--     去掉长度模式的参数，保留其余两项即可」）⇒ 少 2 行（按钮行 + 说明行）
		--   · 宽度上限修改：**只有一个参数**（用户需求 3「仅有一个参数，参数名：宽度上线，
		--     参数值：滑动条，从 25-99，step=5，默认值为 40」）⇒ 整窗只有滑动条那一行
		--   · 移除 / 车站复制：没有参数窗口，走不到这里
		local isWiden = (tool == "widen")
		local hideLenMode = (tool == "module" or isWiden)
		local showKindRows = not isWiden
		-- ★ rev 96：宽度上限窗口只有一个滑动条 —— 雨棚行绝不能漏进来
		--   （widen 工具不复位 state.kind，它可能还停在上一次的 "platform"）。
		if isWiden then showRoof = false end

		-- ★ rev 80（用户反馈「说明文字显示不全」）：说明文字按**可用宽度**折行。
		--   可用宽度 = 控件列 CTRL；换算成 em 用**最坏档字号**（19px）——
		--   在最坏情况下都不溢出，才是真的不溢出。
		--   行数 ≤ EXPLAIN_MAX_LINES（3）；一行时行高仍取 RH（观感与 rev 79 完全一致），
		--   多行时窗口按实测行数长高（`contentH = CONTENT_H - RH + explainH`）。
		--   ★ rev 86：没有长度模式行时（module / widen）**没有说明文字** ⇒ 不折行、高度 0。
		local explainLines, explainH = {}, 0
		if not hideLenMode then
			explainLines = wrapLines(lenExplainText(tool), CTRL / FONT_PX_MAX, EXPLAIN_MAX_LINES)
			explainH = math.max(RH, #explainLines * EXPLAIN_LINE_H)
		end
		local explainLineH = (#explainLines > 0) and (explainH / #explainLines) or 0
		local explainNodes = {}
		for li = 1, #explainLines do
			explainNodes[li] = text(explainLines[li], CTRL, explainLineH,
				"ase.lenmode.explain" .. tostring(li))
		end

		-- ★ rev 82：两颗模式按钮**共用同一字号**（英文档 `Follow longest` 够 16px、
		--   `Follow selection` 只够 14px ⇒ 统一取 14px，整排观感一致）。
		--   中文/繁体档两个标签都是 4 em ⇒ 仍走正文类，观感与旧版完全一致。
		local mode1Label, mode2Label = tr("ase_len_mode1"), tr("ase_len_mode2")
		local modeFontClass, modeFontPx =
			sharedButtonStyle({ mode1Label, mode2Label }, BTN2, MODE_TEXT_INSET)

		-- 横向两列：左 = 固定宽标签，右 = 控件（复刻旧版「设置」面板的观感）。
		-- 每行前面垫一个 SIDE 宽的 spacer —— 玩家需求 rev 62-1：
		--   「插入类型 / 选择轨道」两个标签要离窗口左边缘有点距离。
		--
		-- ★ rev 86：行装配按工具分三种（`showKindRows` / `hideLenMode` / `isWiden`）：
		--   ① 插入 / 替换：类型行 + 资产行 + 长度模式行 + 说明行（原样，四行）；
		--   ② 替换（单模块）：类型行 + 资产行（**去掉长度模式**）；
		--   ③ 宽度上限修改：**只有滑动条那一行**。
		local rows = { spacer(0, TOP) }

		if showKindRows then
			-- 第 1 行：标签「插入类型 / 替换类型」+ 两个类型按钮
			rows[#rows + 1] = sizedBox(H, CONTENT_W, RH, {
				spacer(SIDE, 0),
				text(tr(keyFromState("kindLabelKey", tool, "ase_kind_label_insert")), COL, RH),
				spacer(CGAP, 0),
				-- 按钮比行矮 ⇒ 用上下各 (RH-BTN_H)/2 的 spacer 把它居中；
				-- 两颗按钮固定 BTN 宽、左对齐（不再各占控件列一半 —— 玩家嫌大）。
				sizedBox(V, CTRL, RH, {
					spacer(0, (RH - BTN_H) / 2),
					sizedBox(H, CTRL, BTN_H, {
						kindButton("track", tr("ase_kind_track"), BTN),
						spacer(CGAP, 0),
						kindButton("platform", tr("ase_kind_platform"), BTN),
					}),
					spacer(0, (RH - BTN_H) / 2),
				}),
				spacer(SIDE, 0),
			})
			rows[#rows + 1] = spacer(0, VGAP)
			-- 第 2 行：标签 + 资产下拉（下拉**始终存在**，只换 items —— 保节点数量稳定）
			rows[#rows + 1] = sizedBox(H, CONTENT_W, RH, {
				spacer(SIDE, 0),
				text(tr(labelKey), COL, RH, "ase.asset.label"),
				spacer(CGAP, 0),
				assetCombo(list, current,
					function(i)
						if isPlatform then state.setPlatformIndex(i) else state.setTrackIndex(i) end
					end,
					CTRL),
				spacer(SIDE, 0),
			})
			rows[#rows + 1] = spacer(0, VGAP)
		end

		-- ★ rev 96（用户需求 1）：雨棚配置行 —— 插在「站台下拉」与「长度模式」之间。
		--   只在选中站台且**确实有可用雨棚**时出现（用户需求 2）：
		--   `state.roofVisible()` = kind == "platform" 且候选非空 ⇒ 货运站台自动隐藏。
		if showRoof then
			rows[#rows + 1] = sizedBox(H, CONTENT_W, RH, {
				spacer(SIDE, 0),
				text(tr("ase_roof_name"), COL, RH, "ase.roof.label"),
				spacer(CGAP, 0),
				roofCombo(CTRL),
				spacer(SIDE, 0),
			})
			rows[#rows + 1] = spacer(0, VGAP)
		end

		if isWiden then
			-- ★ rev 86：宽度上限修改工具的唯一一行 ——
			--   标签「宽度上限」（★ rev 87 订正：rev 86 曾照抄用户原文的错别字
			--   「宽度上线」；该"原样照抄"约定已被用户本人撤销）+ `builtin.Slider`
			--   （档位下标 1..16）+ 数值回显。
			--   档位表见 bg_state.widenSteps（25,30,…,95,99）；控件用法照抄原版
			--   gui/main/script_param_util.tl:312-331（value/min/max 都是**档位下标**）。
			--   数值回显是必需的 —— 滑动条本身不显示数字，玩家否则看不出自己设了几格。
			rows[#rows + 1] = sizedBox(H, CONTENT_W, RH, {
				spacer(SIDE, 0),
				text(tr("ase_widen_name"), COL, RH, "ase.widen.label"),
				spacer(CGAP, 0),
				sizedBox(V, CTRL, RH, {
					spacer(0, (RH - SLIDER_H) / 2),
					sizedBox(H, CTRL, SLIDER_H, {
						widenSlider(WIDEN_SLIDER_W),
						spacer(CGAP, 0),
						text(tostring(state.widenWidth), WIDEN_VAL_W, SLIDER_H,
							"ase.widen.value"),
					}),
					spacer(0, (RH - SLIDER_H) / 2),
				}),
				spacer(SIDE, 0),
			})
		elseif not hideLenMode then
			-- 第 3 行：长度建造模式（2026-10-13 用户需求，rev 71）
			--   模式一 = 插入/替换长度跟随车站最大长度（默认）；
			--   模式二 = 插入/替换长度跟随长度最长的那条轨道或站台。
			rows[#rows + 1] = sizedBox(H, CONTENT_W, RH, {
				spacer(SIDE, 0),
				text(tr("ase_len_mode_name"), COL, RH, "ase.lenmode.label"),
				spacer(CGAP, 0),
				sizedBox(V, CTRL, RH, {
					spacer(0, (RH - BTN_H) / 2),
					sizedBox(H, CTRL, BTN_H, {
						modeButton(1, mode1Label, BTN2, modeFontClass, modeFontPx),
						spacer(CGAP, 0),
						modeButton(2, mode2Label, BTN2, modeFontClass, modeFontPx),
					}),
					spacer(0, (RH - BTN_H) / 2),
				}),
				spacer(SIDE, 0),
			})
			rows[#rows + 1] = spacer(0, VGAP)
			-- 第 4 行：模式解释文字（rev 72 按用户需求 4 挪到**按钮正下方**：
			--   左边空出 SIDE+COL+CGAP 的标签列，文字从按钮列起排、宽 = CTRL）。
			--   ★ rev 80：不再假设"一行放得下" —— 行数由 `wrapLines` 实测决定，
			--     一行时行高 = RH（观感与 rev 79 完全一致），多行时 = 行数×EXPLAIN_LINE_H。
			--   ★ rev 81：中文模式一说明变成「插入长度跟随车站最长的轨道和站台」（16 字
			--     ≈ 304px > 244）⇒ 中文现在也折两行；英文模式一（≈24 em）同样两行。
			rows[#rows + 1] = sizedBox(H, CONTENT_W, explainH, {
				spacer(SIDE + COL + CGAP, 0),
				sizedBox(V, CTRL, explainH, explainNodes),
				spacer(SIDE, 0),
			})
		end

		rows[#rows + 1] = spacer(0, TOP)
		-- ★ rev 79：右键捕获节点（零尺寸、不吃鼠标、不占高度）。
		--   放在最后 = 不影响上面任何一行的排版；内容盒是定高的，
		--   它自身尺寸为 0 ⇒ 窗口尺寸/观感与 rev 78 完全一致。
		--   `meta.forceFocusable`：零尺寸节点也要能被 focus() 抢到焦点
		--   （引擎按"焦点链"派发输入动作，没焦点 = handler 永不执行；
		--     官方写法见 popover_react_util.tl:32-38）。
		rows[#rows + 1] = AseBackCapture{ meta = { forceFocusable = true } }

		-- 内容盒高度（★ rev 86：随工具变，必须与上面 rows 的行数**严格一致**，
		--   否则要么留白、要么最后一行被切 —— 见上方各分支的注释）。
		-- ★ rev 96：雨棚行让所有分支各多一行（RH + VGAP）。
		local contentH
		if isWiden then
			contentH = TOP * 2 + RH                                        -- 一行
		elseif hideLenMode then
			contentH = TOP * 2 + RH + VGAP + RH                            -- 两行
			if showRoof then contentH = contentH + RH + VGAP end           -- + 雨棚行
		else
			contentH = CONTENT_H - RH + explainH                           -- 四行（末行可折行）
			if showRoof then contentH = contentH + RH + VGAP end           -- + 雨棚行
		end

		return builtin.Window{
			id = state.ASE_WINDOW_ID,
			-- ★ 玩家需求 4：标题随当前工具变（插入 / 替换）。
			--   ★★ 注意：绝不要给 builtin.Window 传 meta.styleSheet ★★
			--      —— C++ 的 BuiltinWindow 会按内容自算尺寸，再塞 styleSheet 会打架。
			meta = {
				-- ★ 玩家需求 3：隐藏标题栏的关闭按钮。
				--   依据 `builtin.css.lua:2074`：`Window!no-close-button Window::TitleLayout
				--   Button!close { visibility = "none" }`；原版「设置」窗口
				--   （construction.tl:3119）与 popover（popover_react_util.tl:34）都这么写。
				--   目的：玩家一旦关掉就再也找不到入口（我们只有"手持工具时"才开窗）。
				class = "no-close-button",
			},
			title = tr(keyFromState("toolTitleKey", tool, "ase_win_title")),
			-- ★ 必须：窗口 add 后要立刻可见（原版参数窗口用 false 是因为它平时藏着）
			initialVisible = true,
			-- ★★ rev 79 关键修正：这里**改回 true** ★★
			--   病因（rev 79 取证）：`IA_MENU_BACK` 与 `IA_CLOSE_TOPMOST_WINDOW` 绑同一批按键，
			--   而引擎里"关闭最上层窗口"这条路由会把右键交给**最上层窗口**处理。
			--   我们的窗口是 `moveSingletonWindowToFront` 过的最上层窗口，却设了
			--   `closable = false` ⇒ 引擎拿到这次右键后**什么也不做、又不往下传**
			--   ⇒ 建造菜单自己的 quit（`construction.tl:2557`）永远收不到右键
			--   ⇒ **分页关不掉**（用户报的"右键不关分页"）。
			--   ⇒ 现在 `closable = true`（标题栏按钮仍被上面的 `no-close-button` 隐藏），
			--     并在 `onClose` 里走我们自己的 `requestClose()` —— 于是
			--     "引擎原生关最上层窗口"这条路人可用，且效果 = 原版右键关菜单。
			closable = true,
			movable = true,
			-- 不要 pin 按钮：我们没实现 onPinned，留着就是一个点了没反应的图标。
			pinnable = false,
			titleEditable = false,
			-- ★ 玩家需求 2：屏幕右侧、垂直居中。
			--   initialX/Y 是"剩余空间里的比例"（0 贴左/上、0.5 居中、1 贴右/下）。
			initialX = 1,
			initialY = 0.5,
			-- ★ 不要抢焦点：手持工具时世界选择（鼠标/相机）必须留给建造工具，
			--   否则玩家没法点车站。（原版「设置」窗口也是这么关的。）
			--   ★ rev 79：窗口本身仍不抢焦点；**只有**内容里那个零尺寸捕获节点
			--     自己 focus（照抄 callout / popover 的官方写法），而且它
			--     `mouseTransparent` ⇒ 鼠标永远落不到它身上，不会改世界选择行为。
			autoFocusOnBecomingVisible = false,
			autoVisibilityOnFocusChange = false,
			-- 只有这些输入会被窗口吞掉，其余（相机平移/缩放等）继续往下传。
			--   ★ rev 73：补 "IA_MENU_BACK"（右键）—— 它必须**落穿**本窗口到
			--     建造菜单的 quit 处理器（construction.tl:2557），否则右键关不掉
			--     分页。原版 manager_window.tl:8226 的白名单里同样带它。
			--   ★ rev 79：白名单**补齐为原版「管理窗口」的同款清单**
			--     （`manager_window.tl:8226-8270`）。原因：rev 79 起窗口内有一个
			--     **会拿焦点**的捕获节点，而"哪些输入能被本窗口吞掉"由这份清单决定 ——
			--     少了 IA_APPLY / IA_SELECT / IA_ACCEPT / IA_UP..IA_RIGHT / IA_NAV_*，
			--     就会出现"窗口一开、左键点车站没反应"（建造工具的选择器也在 IA 链上）。
			--     原版管理窗口能在开着的时候照样点世界，就是因为它列全了这些。
			inputActionBubbleUpFilter = builtin.type.InputActionBubbleUpFilter.allowOnly{
				"IA_MENU",
				"IA_MENU_BACK",
				"IA_GAME_PAUSE_OR_CYCLE_SPEED",
				"gamePause",
				"gameCycleSpeed",
				"IA_CONTEXT_HELP",
				"IA_GUIDE",
				"IA_CLOSE_TOPMOST_WINDOW",
				"IA_SKIP_VOICEOVER_AND_CUTSCENE",

				-- ★ rev 79 新增（世界交互/确认类 —— 缺一个就可能"点不动车站"）
				"IA_ACCEPT",
				"IA_SELECT",
				"IA_APPLY",
				"IA_UP",
				"IA_DOWN",
				"IA_LEFT",
				"IA_RIGHT",
				"IA_NAV_UP",
				"IA_NAV_DOWN",
				"IA_NAV_LEFT",
				"IA_NAV_RIGHT",
				"IA_OPTION1",
				"IA_OPTION2",

				"IA_CAMERA_PAN",
				"IA_CAMERA_ROTATE_X",
				"IA_CAMERA_TILT",
				"IA_CAMERA_ZOOM_IN",
				"IA_CAMERA_ZOOM_OUT",
				"cameraMoveUp",
				"cameraMoveDown",
				"cameraMoveLeft",
				"cameraMoveRight",
				"cameraRotateLeft",
				"cameraRotateRight",
				"cameraTiltUp",
				"cameraTiltDown",
				"cameraZoomIn",
				"cameraZoomOut",
			},
			-- ★ rev 86：内容盒高度随行数变（见上面 rows 的分支）：
			--   · 插入 / 替换       = 四行（最后一行按实测折行数长高）⇒ 原公式
			--   · 替换（单模块）    = 两行（TOP + RH + VGAP + RH + TOP）
			--   · 宽度上限修改      = 一行（TOP + RH + TOP）
			content = sizedBox(V, CONTENT_W, contentH, rows),
			onClose = function()
				-- ★ rev 79：被"引擎原生关窗"（Esc / 最上层窗口关闭）关掉时，我们**不能**
				--   只把自己藏起来 —— 玩家要的是"右键关闭分页"。所以走统一入口
				--   `requestClose()`（转发原版 `closeConstructionWindow` ⇒ 弹工具栈 +
				--   隐藏建造菜单），它内部会置 `windowDismissed`（插件在"工具变化"时
				--   复位它，玩家再点一次工具就能把窗口叫回来 = 玩家需求 3 的兜底）。
				--
				-- ★★ rev 79.2：**必须先区分"谁在关窗"** ★★
				--   病因（用户实测 + 日志取证）：切到移除工具时，插件走
				--   `removeAllWindows` 收参数窗口，**引擎随即回调本 onClose**。
				--   此时 `cachedTool` 是 `"remove"`（非 nil）⇒ rev 79 那道
				--   `cachedTool == nil` 的闸门**拦不住** ⇒ 我们顺手 fire 了
				--   `closeConstructionWindow` ⇒ **整个建造分页被关掉**
				--   （用户原话："切换到移除工具…类似于右键，会把整个分页都给关掉了"）。
				--   日志原句：`右键关闭请求（来源=window-onClose，tool=remove）`。
				--   正解：用"**此刻是否还该显示参数窗口**"作判据（= 模块级
				--   `wantsParamsWindow`，由插件每步镜像 `wantTool`）——
				--     · 切到移除 / 切到别的分页 / 菜单已关 ⇒ 它已是 false ⇒ 只收窗；
				--     · 玩家手持插入/替换时按 Esc 走原生关窗 ⇒ 它是 true ⇒ 关分页（路线②保留）。
				--   再叠一层 `windowDismissed`：玩家刚用右键关过分页时该标记已置位，
				--   同一帧里引擎又回调 onClose 也不会重复 fire（幂等，只是省一条日志）。
				local alreadyDismissed = (state.windowDismissed == true)
				local playerIntent = wantsParamsWindow and not alreadyDismissed
				state.windowDismissed = true
				if not playerIntent then
					log("[ASE] 窗口 onClose：判**非玩家意图** ⇒ 只收窗，不动建造分页"
						.. "（wantsParamsWindow=" .. tostring(wantsParamsWindow)
						.. "，dismissed=" .. tostring(alreadyDismissed) .. "）")
					return
				end
				requestClose("window-onClose")
			end,
		}
	end)

-- ===== 插件：每帧裁决窗口开关 ================================================

--- 窗口 API。容器没就绪 / 已过期时返回 nil（game_react_globals.tl:14 的约定）。
local function getWindowApi()
	local ok, api_ = pcall(function() return game_react_globals.getDefaultWindowApi() end)
	if ok and api_ ~= nil then return api_ end
	return nil
end

-- ===== ★★ 多 handler 仲裁（rev 64：窗口"切回分页不再弹"的真凶）★★ =============
--
-- 背景（实测日志取证，见 bg_state.arbitrateHandler 上的长注释）：
--   插件实例被重建（切分页 / GUI 重载）时 `react.useRef` 会拿到**全新的 ref**
--   ⇒ `if not installed:get() then … react.onStep(…) end` **又注册一个** handler，
--   而旧实例的 handler 没被摘掉。后果是"每帧被采样两次"，两次采样抢同一个帧计数差值
--   ⇒ 第一个判"还手持"、第二个判"已放开" ⇒ 窗口开了当帧就被关掉，
--   玩家看到的现象就是「切回车站编辑页，窗口不再弹出来」。
--
-- 引擎没给我们注销 handler 的接口 ⇒ 用**令牌仲裁**保证只有一个真正干活：
--   · `stepTick`  所有 handler 每次被调用都 +1
--   · `activeSeenTick`  当前生效者上次被调用时的 tick
--   · `activeHandler`   当前生效者的令牌（注册时就抢占，保证"最新实例优先"）
-- 生效者若已随实例死掉，`stepTick - activeSeenTick` 会持续变大 ⇒
-- 在 ARB_STALE 步之后由幸存者接管（见 bg_state.arbitrateHandler，有离线单测）。
local stepTick = 0
local activeSeenTick = 0
local activeHandler = nil

--- 注册序号（诊断用）：>1 就说明确实出现了多实例并存 ——
---   日志里能看到 `[ASE] 窗口：插件 handler 注册 #2（并存 N）`，
---   下次再遇到"窗口不弹"就能立刻判断是不是这个原因。
local handlerSeq = 0

--- 允许"当前生效者连续多少步没出现"就认为它已死、由幸存者接管。
local ARB_STALE = 2

--- 帧计数采样的容错步数（见 bg_state.sampleFrames 的说明）：允许隔一步没推进。
local FRAME_TOLERANCE = 1

-- ===== 插件 ==================================================================

--- 工具槽标签（日志用）。
local function slotLabel(slot)
	-- ★ rev 86：六个槽都要报名字 —— 诊断日志里冒出 "nil" 会让排查走偏。
	--   ★ rev 90：删第一种复制（copy 槽）；copy2 之前漏报名字，顺手补上。
	if slot == "insert" then return "insert" end
	if slot == "replace" then return "replace" end
	if slot == "remove" then return "remove" end
	if slot == "module" then return "module" end
	if slot == "widen" then return "widen" end
	if slot == "copy2" then return "copy2" end
	return "nil"
end

--- ★ rev 79：既有的"按下右键先转发 + onStep 延迟复核兜底"逻辑**原样保留**，
---   只是把落点统一到模块级 `requestClose()`（定义见文件上半部分，
---   `pendingCloseAt` / `CLOSE_VERIFY_DELAY` 也在那里声明 —— rev 79 上移，
---   因为窗口内的捕获节点 `AseBackCapture` 必须先用它们）。

local AseWindowBootstrap = react.RegisterPluginRecipe(mod_entry_point.ModEntryPointExtension,
	"AseWindowBootstrap", function()
		-- ★ rev 76：右键关闭分页的 handler 挂在这里（常驻插件），不再挂在窗口
		--   wrapper 里。理由（rev 74 实测教训）：挂在窗口里的 handler 随窗口
		--   挂载而存在 —— 窗口一旦 dismissed/未挂载（如上一轮被 Esc 关过），
		--   插入工具下右键就没人接（用户实测：替换能关、插入不能，唯一说得通
		--   的差异就是窗口挂载状态）。插件挂在 ModEntryPointExtension 上，
		--   与窗口可见性解耦 ⇒ 无论窗口开没开、手持哪个工具，右键都有效。
		--   · 行为 = 转发引擎的 "closeConstructionWindow" 事件（construction.tl:4999
		--     ConstructionListWindow 注册的 handler = 菜单自己的 quit：隐藏菜单 +
		--     pop 工具栈），与原版"右键落穿关菜单"观感一致。
		--   · iaHandler 默认**消费**动作 ⇒ 建造菜单自己的 quit 不会重复执行。
		--   · 手柄不接管：IA_MENU_BACK 在手柄上承担"中止当前动作"的职责
		--     （construction_react_util.tl:1439），鼠标判定照抄 :58 的
		--     isGamepadInputMode（api.util.getInputMode）。
		--   · 每次触发留一条日志（右键是低频动作，直接 log 不限流）⇒ 下一轮
		--     用户实测若仍有关不了的分支，日志能立刻判定 handler 有没有跑到。
		--   · 门禁用 iaHandler 的**第二参 isEnabledFn**（禁用时 handler 整体不启用
		--     ⇒ 右键照常落穿给菜单自己的 quit，与原版 react.iaHandler(onSelect,
		--     canApply) 同款用法）。只在"此刻手持我们的某个工具且非手柄"时启用
		--     —— cachedTool 由下面的 onStep 每帧更新。没有这个门禁，常驻 handler
		--     会在全 GUI 会话里吞掉右键（建造菜单外也生效）—— 绝不能。
		-- ★★ rev 79 结论修正（用游戏 stdout.txt 取证）★★
		--   这一条（插件级 handler）**从未被引擎派发过** —— 用户实测日志里连一条
		--   `右键（IA_MENU_BACK）handler 触发` 都没有。原因见文件上半部分的长注释：
		--   输入动作按**焦点链**派发，而插件返回的是零尺寸、不可聚焦、永不 focus 的
		--   空 FloatingLayout ⇒ 注册在这里的 IA 是死代码。
		--   ⇒ rev 79 起真正的落点是窗口内的 `AseBackCapture`（自己抢焦点）。
		--   ⚠️ 这一段**保留**：① 它无害（不派发就等于不存在）；② 万一将来引擎改成
		--     全局派发，它会自动变成第二道保险；③ 它仍然负责"手柄不接管"这类门禁语义。
		local function rightClickEnabled()
			if cachedTool == nil then return false end
			local gamepad = false
			pcall(function()
				gamepad = (api.util.getInputMode() == api.type["enum"].InputMode.Gamepad)
			end)
			return not gamepad
		end
		react.useInputAction("IA_MENU_BACK", react.iaHandler(function()
			requestClose("plugin-IA_MENU_BACK")
		end, rightClickEnabled))

		-- useRef 是"每个实例一次"：重渲染时不会重复注册 onStep。
		-- ⚠️ 但它**挡不住实例重建**（切分页 / GUI 重载会拿到全新 ref）——
		--    多出来的 handler 由上面的令牌仲裁收拾。
		local installed = react.useRef(false)
		local lastHeldTool = react.useRef(nil)
		if not installed:get() then
			installed:set(true)

			-- 本次注册的令牌，并抢占"当前生效者"（最新实例优先）
			local myToken = {}
			activeHandler = myToken
			handlerSeq = handlerSeq + 1
			-- ★ 诊断：注册序号 >1 = 插件实例被重建而旧 handler 没被摘掉（rev 64 的真凶）。
			--   注册时表长不代表并存数，所以只报序号 —— 配合 `窗口工具` 日志一起看。
			log(string.format("窗口：插件 handler 注册 #%d（切分页/GUI 重载会重建插件实例）",
				handlerSeq))

			-- 去抖计数器（说明见文件顶部的 OPEN_FRAMES）
			local heldFrames = 0    -- 净存活帧数（命中 +1 / 未命中 -1，下限 0）
			local absentFrames = 0  -- 连续多少帧看不到窗口（而我们想要它）
			local wantMissFrames = 0 -- 连续多少帧"不想要窗口"（关闭方向去抖，见 CLOSE_FRAMES）
			local anyAlive = false  -- 本分页此刻是否在显示（压制原版「设置」窗口用）

			-- ★ 采样状态必须**本次注册私有**：放模块级会被并存的另一个 handler
			--   抢走判定状态，那正是 rev 63 起窗口反复开合的原因。
			--
			-- ★★ rev 65：主判据是 `lastAdvanceAt`（时间窗口），不是"差值" ★★
			--   `lastAdvanceAt[slot]` = 该槽帧计数"最后一次推进"的时刻（秒）。
			--   判活 = `now - lastAdvanceAt[slot] <= ALIVE_WINDOW`。
			--   ⇒ **幂等**：一帧内 onStep 被调 1 次还是 5 次都读到同一个值，
			--     不会像 rev 63/64 那样"第一次消费掉差值、第二次误判已放开"。
			--   初值给一个很远的过去时刻 ⇒ 开局必然判"没在渲染"（不误开窗）。
			local lastAdvanceAt = { insert = -1e9, replace = -1e9 }
			-- 下面两个只在 `os.clock()` 不可用时当兜底（旧路径，见采样分支）。
			local alivePrev = { insert = 0, replace = 0 }
			local aliveMiss = { insert = 0, replace = 0 }
			--- 诊断日志去重：只在"解析出的工具"变化时打一条。日志里能一眼看出：
			---   ① 窗口认为当前是哪个工具；② 两个 isActive 标记到底是不是同时为真。
			--- ⚠️ 每个注册各持一份（放模块级会让并存的 handler 互相吞日志）。
			local lastLoggedTool = "\0"
			local stepSeen = 0      -- 诊断：本注册见过多少"步"（用来判断一帧几次调用）

			react.onStep(function()
				-- ⓪ 仲裁：不是当前生效者就直接退出（不碰任何共享采样状态）。
				--   ⚠️ 全部带 nil 守卫：这段是**每帧**路径，一旦抛错就是每秒几十条日志。
				stepTick = stepTick + 1
				local active, steal = true, false
				if state.arbitrateHandler ~= nil then
					pcall(function()
						active, steal = state.arbitrateHandler(
							stepTick, activeSeenTick, (activeHandler == myToken), ARB_STALE)
					end)
				end
				if not active then return end
				if steal then
					activeHandler = myToken
					-- 接管时清掉旧的采样残留（差值兜底路径用）；时间窗口那条路**不动**
					-- `lastAdvanceAt` —— 它本来就该按"真实推进时刻"自然老化。
					local nowFrames = state.ui.frames or {}
					alivePrev.insert = tonumber(nowFrames.insert) or 0
					alivePrev.replace = tonumber(nowFrames.replace) or 0
					aliveMiss = { insert = 0, replace = 0 }
				end
				activeSeenTick = stepTick
				stepSeen = stepSeen + 1

				-- ① 采样：条目"此刻还在渲染吗"。
				--    ★★ 主路径 = 时间窗口（rev 65）：判据是"帧计数最后一次推进距今多久"，
				--       幂等 ⇒ 一帧内被调几次都不会算错（旧"差值"路径的病根，见文件顶部）。
				--    兜底 = `os.clock()` 不可用时退回"差值 + 容错"（旧路径，仍可用）。
				local cur = state.ui.frames or {}
				local alive = { insert = false, replace = false }
				local nowSec = nowSeconds()
				if nowSec ~= nil and state.noteAdvance ~= nil and state.aliveFromAdvances ~= nil then
					pcall(function()
						alivePrev = state.noteAdvance(lastAdvanceAt, cur, alivePrev, nowSec)
						alive = state.aliveFromAdvances(lastAdvanceAt, nowSec, ALIVE_WINDOW)
					end)
				elseif state.sampleFrames ~= nil then
					pcall(function()
						alive, aliveMiss = state.sampleFrames(alivePrev, cur, aliveMiss, FRAME_TOLERANCE)
					end)
					alivePrev.insert = tonumber(cur.insert) or 0
					alivePrev.replace = tonumber(cur.replace) or 0
				else
					-- 最后回落：万一 bg_state 是旧版缓存（只有严格版）也别整个窗口失灵
					pcall(function() alive = state.aliveFromFrames(alivePrev, cur) end)
					alivePrev.insert = tonumber(cur.insert) or 0
					alivePrev.replace = tonumber(cur.replace) or 0
				end
				local tool = nil
				pcall(function() tool = state.activeTool(alive) end)

				-- ★★ 世界心跳（rev 70）：挂载表说"还挂着"但引擎早已停喂世界回调
				--    ⇒ 工具其实已被换下（切分页时其它信号全瞎，见 HEARTBEAT_STALE 注释）
				--    ⇒ 把"手持"降级为"没手持"⇒ 走正常的收窗去抖路径。
				--    误关自愈：filter 一恢复，activeTool 立刻又给结论 ⇒ 窗口重开。
				if tool ~= nil and state.heartbeatStale ~= nil and nowSec ~= nil then
					local stale = nil
					pcall(function() stale = state.heartbeatStale(nowSec, HEARTBEAT_STALE) end)
					if stale == true then tool = nil end
				end

				cachedTool = tool      -- 窗口 recipe 的标题 / 标签读它
				-- ★ rev 79.2：把 ④ 处的判据提前镜像到模块级（窗口 onClose 要读它，见其注释）。
				--   注意必须**先**于任何 return/早退更新 —— 放在这里（紧跟 cachedTool）最安全。
				-- ★★ rev 86：「这个工具该不该弹参数窗口」的**唯一真值** = `state.hasParamsWindow`
				--   （bg_state：插入 / 替换 / 替换（单模块）/ 宽度上限修改 = 有；
				--     移除 / 车站复制 = 无）。
				--   为什么不在这里再写一遍 if-else：rev 78 与 rev 79 两次返工都是
				--   "新增/去掉一个工具时忘了同步这行判据" ⇒ 现在名单只存在于 bg_state 一处。
				wantsParamsWindow = false
				if state.hasParamsWindow ~= nil then
					local okW, w = pcall(state.hasParamsWindow, tool)
					if okW and w == true then wantsParamsWindow = true end
					-- ★ rev 79 的**世界侧证据闸门**（保留）：`activeTool` 依赖挂载/卸载事件，
					--   而切工具时上一条工具的 unmount 事件可能没送到（实测过）⇒ 它可能
					--   仍报上一个参数工具。此时若世界回调给出的证据来自一个**没有参数
					--   窗口**的工具（remove / copy），就无条件认定不该弹 —— 这条证据
					--   只可能来自当前生效的那个工具本身（filter 每帧被它触发）。
					if wantsParamsWindow and type(state.toolEvidence) == "string" then
						local okE, mine = pcall(state.hasParamsWindow, state.toolEvidence)
						if okE and mine == false then wantsParamsWindow = false end
					end
				end
				-- ★ rev 67：压住原版「设置」窗口的判据改成"此刻是否真的手持工具"
				--   （= `activeTool` 的结论），不再用帧计数 —— 后者在 React GUI 里
				--   根本不推进（实测停在 1/1），会导致压制时有时无。
				anyAlive = (tool ~= nil)

				-- 工具全部放开 ⇒ 清掉"世界侧证据"，免得下次打开分页沿用上一轮的旧标题
				-- （clearToolEvidence 内部有去重，不会每帧 touch）。
				if tool == nil and state.clearToolEvidence ~= nil then
					pcall(state.clearToolEvidence)
				end

				-- ② 去抖：必须**连续 OPEN_FRAMES 帧**都看到条目在渲染，才算真的手持。
				--    这一条专治"切分页时旧的条目多渲染一两帧 ⇒ 窗口闪一下"。
				--    ★★ rev 65：改成"净增 / 缓降"（命中 +1、未命中 -1）★★
				--      rev 64 是"未命中直接清零"，一旦判定有任何抖动就永远攒不够 ⇒
				--      窗口再也不弹（玩家报的 bug）。缓降让它扛得住偶发单帧未命中，
				--      而真放开时 3 次未命中就归零 ⇒ 收起依旧干净。
				--    ★★★ rev 68：缓降**必须带上限**（`HELD_CAP`），否则手持多久、
				--       放开后就要等多久才收窗 —— 玩家报的「切分页窗口不消失」正是它。
				--       计数推进交给纯函数 `bg_state.advanceHeld`（可离线单测）。
				local hasTool = (tool ~= nil)
				local stepped = false
				if state.advanceHeld ~= nil then
					local okA, h = pcall(state.advanceHeld, heldFrames, hasTool, HELD_CAP)
					if okA and type(h) == "number" then
						heldFrames = h
						stepped = true
					end
				end
				if not stepped then
					-- 回落：bg_state 是旧版缓存时也要能工作（这里同样带上限）
					if hasTool then
						heldFrames = math.min(HELD_CAP, heldFrames + 1)
					else
						heldFrames = math.max(0, heldFrames - 1)
					end
				end
				local held = (heldFrames >= OPEN_FRAMES)

				-- ③ 玩家需求 3 的兜底：手持状态**真正建立**（含两个工具间切换）时
				--    复位"玩家关过"的标记 ⇒ 每次点工具都会再弹一次，绝不会关了就打不开。
				--    ⚠️ 只在 held 为真时复位 —— 切分页那一两帧的残留渲染不会触发。
				if held then
					if tool ~= lastHeldTool:get() then
						lastHeldTool:set(tool)
						state.windowDismissed = false
					end
				else
					lastHeldTool:set(nil)
				end

				if tool ~= lastLoggedTool then
					lastLoggedTool = tool
					-- 诊断字段（rev 67 起，"动作挂载 / 事件链"是排查的第一线索）：
					--   · `动作挂载` = ★主判据★ 两个工具的"世界动作"各自是否挂在工具栈上
					--     （**事件驱动**，与帧率无关）。正常时**同一时刻只有一个为 true**。
					--   · `事件链` = 有没有**见过**挂载事件。若一直显示 `未接上`，
					--     说明包裹 `params.setActionFn` 那招没生效（去看 bg_editor_tool
					--     有没有打 `世界动作挂载事件已接上`）⇒ 只剩分页闸门在工作，
					--     此时标题会退回"兜底路径"，可能偶尔不准。
					--   · 其余字段（帧计数 / step / isActive / 世界侧证据）都是**兜底路径**
					--     的旧信息，只在"事件链未接上"时才有参考价值；帧计数停在同一个值
					--     是**正常**的（React GUI 不按帧渲染）。
					-- ★ rev 79：三个槽都打出来（插/替/移）—— 排查"切到移除窗口不收"
					--   时，`动作挂载` 这一项就是第一线索。
					local heldDesc = string.format("%s/%s/%s",
						tostring(state.actionHeld and state.actionHeld.insert),
						tostring(state.actionHeld and state.actionHeld.replace),
						tostring(state.actionHeld and state.actionHeld.remove))
					local chainDesc = "未接上"
					if state.hasActionHeld ~= nil then
						local okH, has = pcall(state.hasActionHeld)
						if okH and has == true then chainDesc = "已接上" end
					end
					-- ★ rev 69 新增：**三道分页闸门的原始读数**。
					--   排查"切分页不关窗"时，这一项决定下一步往哪查：
					--     · `页=f`            ⇒ tab 可见性闸门生效（那就已经收窗了）；
					--     · `页=t 栈=n 暂停=n` ⇒ 三道闸门**都无法判定**本页是否还在活动
					--        ⇒ 只能靠世界动作挂载表，而它在换页时可能并不卸载
					--        ⇒ 这就是"窗口收不住"的直接原因（下一版就按这个结论修）。
					--     · `栈=f` / `暂停=f`  ⇒ 新加的两道闸门确实生效了。
					local gateDesc = "n/a"
					if state.gateDiag ~= nil then
						local okG, g = pcall(state.gateDiag)
						if okG and type(g) == "string" then gateDesc = g end
					end
					log(string.format(
						"窗口工具：%s（动作挂载 %s，事件链=%s，闸门[%s]，帧计数 %d/%d，step=%d，isActive=%s/%s，世界侧证据=%s）",
						slotLabel(tool), heldDesc, chainDesc, gateDesc,
						tonumber(cur.insert) or 0, tonumber(cur.replace) or 0,
						stepSeen,
						tostring(state.ui.insert), tostring(state.ui.replace),
						tostring(state.toolEvidence)))
				end

				-- ④ 决定窗口该开该关
				--   ★ rev 78（用户需求 2）：**移除工具没有参数 ⇒ 不弹参数窗口**。
				--     判据 = `tool`（=`bg_state.activeTool` 的结论，含 "remove"）。
				--     移除时 want 直接为假 ⇒ 走下面正常的"收窗去抖"路径（和切分页
				--     收窗是同一套机制，玩家视角就是"切到移除，参数窗口自己关了"）。
				--   ★★ rev 79 加固（用户实测"切到移除工具也没关"）★★
				--     真因：`RemoveRecipe` 当时**没包窗口包装**（bg_editor_tool 里
				--     `local RemoveRecipe = RawRemoveRecipe`）⇒ 它的世界动作挂载/卸载
				--     都不进 `actionHeld`；而切工具时**上一条工具的 unmount 事件可能
				--     没送到**（实测日志：切到移除后仍打印 `动作挂载 false/true`，
				--     即 replace 还挂着）⇒ `activeTool()` 一直返回上一个工具
				--     ⇒ 窗口既没收、标题也还是「替换」。
				--     rev 79 两处一起修：① bg_editor_tool 把移除也包上（挂载表三槽齐活）；
				--     ② 这里再加一道"世界侧证据"闸门 —— 移除工具的世界回调一旦报
				--        `remove`，就**无条件**认定没手持参数工具（它的证据只可能来自
				--        当前生效的工具本身）。
				--   ★ rev 79.2：判据收敛到模块级 `wantsParamsWindow`（本函数上半部分设置），
				--     让"窗口该不该显示"与"onClose 要不要关分页"共用同一个真值。
				local wantTool = wantsParamsWindow
				local want = wantTool and held and not state.windowDismissed

				-- ★★ rev 78：右键关闭的**自愈复核**（用户实测：刚打开分页时插入工具下
				--   右键关不掉，切到替换/移除再切回来就正常 —— 说明"这一次"的分发不可靠）。
				--   按下右键时已经转发过原版 `closeConstructionWindow`（→ 原版 quit()），
				--   这里延迟复核：菜单**仍然可见** ⇒ 说明那条路这次没生效 ⇒ 直接做
				--   原版 quit() 的同款动作（依据 construction.tl:4988-5002）：
				--     ① `constructionMenuQuit` 事件 = 弹掉建造工具（:4571 的注册处）；
				--     ② 隐藏建造窗口与参数窗口（:4999-5000）。
				--   三者都是原版自己的动作 ⇒ 不引入新语义，只是"替引擎把它该做的事做掉"。
				if pendingCloseAt ~= nil then
					local nowC = nowSeconds()
					if nowC == nil or (nowC - pendingCloseAt) > CLOSE_VERIFY_DELAY then
						pendingCloseAt = nil
						local visMenu = nil
						pcall(function() visMenu = api.gui.byId.isVisible("menu.construction.react") end)
						if visMenu == true then
							log("[ASE] 右键复核：建造菜单仍可见 ⇒ 兜底关闭（弹工具栈 + 隐藏窗口）")
							pcall(function() api.gui.fireReactEvent("constructionMenuQuit", {}) end)
							pcall(function()
								api.gui.byId.setVisible(state.NATIVE_SETTINGS_WINDOW_ID, false)
							end)
							pcall(function() api.gui.byId.setVisible("menu.construction.react", false) end)
						end
					end
				end

				local wapi = getWindowApi()
				if wapi == nil then return end

				-- 用引擎自己的可见性做真值，不缓存开关状态（GUI 重载后缓存会骗人）
				local isOpen = false
				pcall(function() isOpen = api.gui.byId.isVisible(state.ASE_WINDOW_ID) end)

				-- ★ 引擎可能在菜单切换的那一瞬间把窗口临时藏掉 ⇒ **不能**一看见 false
				--   就 remove + add（那正是"闪一下"的第二个来源：窗口被销毁重建）。
				--   要求"连续 OPEN_FRAMES 帧都看不见"才重新创建。
				if isOpen then absentFrames = 0 else absentFrames = absentFrames + 1 end

				-- ★ rev 65：关闭方向也去抖（CLOSE_FRAMES）。判定偶发抖动时
				--   `want` 会短暂为假，立刻 remove 就是玩家看到的"闪"。
				if want then wantMissFrames = 0 else wantMissFrames = wantMissFrames + 1 end

				local shouldOpen = want and (not isOpen) and (absentFrames >= OPEN_FRAMES)
				local shouldClose = (not want) and isOpen and (wantMissFrames >= CLOSE_FRAMES)
				if not shouldOpen and not shouldClose then return end

				local ok, err = pcall(function()
					-- 先 remove 再 add：引擎文档写明 addSingletonWindow 复用旧窗口时
					-- **不会**改变可见性，而旧实例可能正处在"存在但被关掉"的状态。
					wapi.removeAllWindows(AseEditorWindow)
					if shouldOpen then
						-- 参数表可以为空（窗口内容全部来自 recipe 自身）。
						wapi.addSingletonWindow(AseEditorWindow, {})
						wapi.moveSingletonWindowToFront(AseEditorWindow)
						-- 双保险：initialVisible 已设 true，这里再显式抬一次（原版与
						-- `blueprint_demo/manager.lua:109-111` 都是 add + setVisible(true)）。
						api.gui.byId.setVisible(state.ASE_WINDOW_ID, true)
					end
				end)
				if ok then
					log("窗口：", shouldOpen and ("打开（" .. tostring(tool) .. "）") or "关闭")
				else
					log("窗口开关失败（已吞）: ", tostring(err))
				end
			end)

			-- 手持本工具期间压住原版「设置」窗口。
			--   我们零参数时它本不该出现，但 range mod 会把 `hasEntityParams()` 顶成 true
			--   ⇒ 窗口会带着「设置」标题冒出来却是空的。用公开 API + 稳定 id 压住；
			--   引擎自己的 updateVisibility 会在定义变化时把它翻回来，所以按 0.2s 重申。
			--
			-- ★★ 只在本分页**真的在显示**时压制（`anyAlive` = 帧计数还在推进）★★
			--   旧代码用的是 `state.uiActive()` —— 一个"渲染过就永不清零"的粘滞标记
			--   ⇒ 一旦用过本工具，之后无论切到哪个分页都在压制。而「站台 / 轨道 / 建筑」
			--   那些分页的原版工具是**需要**显示「设置」窗口的 ⇒ 压制与引擎的
			--   updateVisibility 互相拉锯 = 玩家看到的"点其他分页闪一下设置窗口"。
			react.onStepTimer(function()
				if not state.suppressNativeSettingsWindow then return end
				if not anyAlive then return end
				pcall(function() api.gui.byId.setVisible(state.NATIVE_SETTINGS_WINDOW_ID, false) end)
			end, 0.2)
		end

		-- ★ 必须返回一个**零尺寸、不参与输入**的节点：
		--   game.tl:79 把每个插件包进
		--     builtin.FloatingLayoutChild{ h = 0, v = 0, item = pluginInstance }
		--   而这个 FloatingLayoutChild 的父级是该层最外层的 FloatingLayout（铺满屏幕）。
		--   ⇒ 若这里返回一个会**撑满父级**的布局（BoxLayout 就是），
		--     就等于在全屏最上层盖了一块透明遮罩 ⇒ **整个世界的左键都会被吃掉**
		--     （点建筑不弹面板、放不下建筑）。
		--   ⇒ 原版与社区一致的做法：返回**空 FloatingLayout**（无子节点 ⇒ 零尺寸）。
		--     参考社区 mod `devers_1`(6418700) 的 DeversMenuPlugin
		--     与 `blueprint_demo`(6416877) 的同款返回。
		--   ⚠️ 也不能返回 nil：FloatingLayoutChild 会直接
		--     error("builtin.FloatingLayoutChild: item must not be nil")。
		return builtin.FloatingLayout{ children = {} }
	end)

-- ===== 导出 ==================================================================
--
-- ⚠️ loaderHelper:useFn 会先调 data() 拿模块表，再按 `fileName@<名字>` 查函数。
--   少了 data() 会直接报 "function data() not defined"。文件末再 return M，
--   让 require/ug_require 路径也能用。

local M = {
	AseWindowBootstrap = AseWindowBootstrap,
	AseEditorWindow = AseEditorWindow,
}

function data()
	return M
end

return M
