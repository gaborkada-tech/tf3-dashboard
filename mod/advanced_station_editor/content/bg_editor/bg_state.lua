--[[----------------------------------------------------------------------------
bg_state.lua —— 工具选项的**共享状态** + 下拉数据（纯逻辑，可离线单测）

为什么需要它（路线 B，2026-10-12）：
  · 「插入 / 替换模块列」的参数**曾经**放在原版建造参数窗口（左栏「设置」面板）里。
    该窗口是**全局单例**，参数管道（`getConstructionDefinitions` / `getConstructionParams`
    的下标映射）被多个 mod 猴补丁，其中
    「Cargo & Passenger Station Range」会把 `definition.params` **整表替换**、
    并往实体 `desc.params` 追加参数（⇒ `hasEntityParams()` 恒真）——
    于是那块面板会变成「有标题、正文空白」。
  · 现在改成我们自己的独立窗口，选择状态必须有一个**两个脚本都能看到**的落脚点：
        gui/construction/tools/bg_editor_tool.script.lua  ← 动作 recipe 读它
        gui/construction/tools/bg_editor_window.script.lua ← 窗口控件写它
  · base/init.lua:60-96 的 `_ug_loadedModules` 按**解析后的绝对路径**缓存 ⇒
    两处 `ug_require` 同一路径只会实例化一次 ⇒ 天然共享（不需要全局变量）。

对外 API
  S.kind / S.trackIdx / S.platformIdx   当前选择
  S.lengthMode                          长度建造模式：1 = 车站最大长度（默认），2 = 跟随选中列
  S.setLengthMode(n)                    切换长度建造模式（只接受 1 / 2）
  S.setLengthMode(m)                    切换长度建造模式（1=车站最大长度 2=跟随选中）
  S.lengthModeExplainKey(tool)          纯函数：模式 × 当前工具 → 窗口说明文字的翻译键
  S.tracks  [{path,label}]   S.platforms [{path,label,span}]
  S.yearFilter                          年份筛选实况（只读快照，每次 ensureAssets 刷新）
                                        { enabled, raw, source, year, active }
                                        —— 开关来自 mod.json 的 params（mod 详情页的「设置」区）
  S.assetsYear                          上次枚举/重筛时用的年份（年份推进检测的基准，见 ensureAssets）
  S.assetEpoch(force)                   ★窗口订阅用：开了年份筛选 ⇒ 返回当前年份（年份一变就换值
                                        ⇒ 引擎重渲染窗口 ⇒ 列表自动跟上时间流逝）；没开 ⇒ 恒 0
  S.keepSelection(oldList, oldIdx, newList)
                                        纯函数：列表换血后把下标挪回原来选中的那条（找不到返回 nil）
  S.rev                                 每次有效改动 +1（窗口用它触发重渲染）
  S.ensureAssets()                      惰性枚举资源（带 `[ASE] 素材枚举` 日志）
  S.setKind / setTrackIndex / setPlatformIndex
  S.resolve()                           纯函数：把选择翻译成工具动作要的 opt 表

  S.actionHeld = { insert = bool, replace = bool }   ★主判据：世界动作是否挂在工具栈上
  S.noteActionMount(slot) / noteActionUnmount(slot)  工具侧包的"世界动作 fn"挂载/卸载时调
  S.runActionHeld()                         纯读数：insert | replace | nil | false(无法判定)
  S.setPageProbe(fn) / S.runPageProbe()     ★分页闸门：本分页 tab 是否还可见（true/false/nil）
  S.activeTool(alive)                       精确判定：此刻手持哪个工具（nil = 没有）
  S.ui = { insert = bool, replace = bool, frames = {insert, replace} }  仅回落路径用
  S.noteToolAlive(slot)                     工具侧 wrapper 渲染时调：帧计数 +1（仅回落路径）
  S.noteAdvance(lastAt, cur, prev, now)     回落用：刷新"最后一次推进"时刻，返回新 prev
  S.aliveFromAdvances(lastAt, now, window)  回落用：时间窗口判活
  S.sampleFrames(prev, cur, miss, tol)      回落用：帧计数之差
  S.aliveFromFrames(prev, cur)              同上，严格版（tol = 0）
  S.arbitrateHandler(tick, seen, mine, lim) 纯函数：多个 onStep handler 共存时谁生效
  S.advanceHeld(held, hasTool, cap)         纯函数：手持去抖计数（★cap 必须有上限，否则窗口关不掉）
  S.noteToolInUse(tool)                     工具的世界回调声明"我在被使用"（回落证据）
  S.clearToolEvidence()                     没有工具在手持时清证据（窗口插件每帧调）
  S.toolTitleKey(tool)                      工具槽 → 窗口标题的翻译键
  S.suppressNativeSettingsWindow = true     手持本工具时压住原版「设置」窗口

------------------------------------------------------------------------------]]

local ops

-- 与 bg_editor_tool.script.lua 同一套「多种加载方式都试一遍」的守卫：
-- 任一路径成功即可；解析后是同一个缓存键，所以不会造出第二份 bg_ops。
local function tryLoad(paths)
	for _, p in ipairs(paths) do
		local ok, m = pcall(function() return require(p) end)
		if ok and type(m) == "table" then return m end
		local ok2, m2 = pcall(function() return ug_require(p) end)
		if ok2 and type(m2) == "table" then return m2 end
	end
	return nil
end

ops = tryLoad({
	"advanced_station_editor::/bg_editor/bg_ops.lua",
	"/bg_editor/bg_ops.lua",
})

local S = {}

S.kind = "track"        -- "track" | "platform"
S.trackIdx = 1
S.platformIdx = 1
S.rev = 0

--- 长度建造模式（2026-10-13 用户需求，rev 71）：
--   1 = 插入/替换长度跟随**车站最大长度**（旧行为，默认）；
--   2 = 插入/替换长度跟随**选中的轨道或站台**（新列的 j 范围与选中列一致）。
--   内核侧的语义见 bg_layout.planInsert / planReplace 的 `spec.followSelected`。
S.lengthMode = 1

--- ★ rev 96（用户需求 2026-11-06）：雨棚下拉。
--   · `S.roofs` = **可用的雨棚候选**（不含"无雨棚"；由 bg_ops.listRoofs 按槽位 type +
--     当前年代枚举 —— 货运站台没有 cargo_platform_roof 模块 ⇒ 这里恒为空 ⇒ UI 隐藏）；
--   · `S.roofIdx` = 下拉下标，**1 = 无雨棚**，n+1 = S.roofs[n]；
--   · `S.roofKey` = 「站台种类|年份」缓存键，变了才重新枚举（窗口每帧渲染，不能每帧扫仓库）。
S.roofs = {}
S.roofIdx = 1
S.roofKey = nil

--- ★ rev 86（用户需求）：宽度上限修改工具的滑动条取值。
--   「参数值：滑动条，从 25-99，step=5，默认值为 40」—— 单位是**车站宽度格数**。
--   换算到车站脚本的 `forwardDist` 是 `宽度 - 10`（用户要求"需要将设置的参数转化为
--   车站的 forwardDist"），依据见 bg_ops.WIDE_FORWARD_OFFSET：
--     原版 backwardDist = 8、forwardDist = 15 ⇒ 宽度 = 8 + 15 + 2 = 25
--     ⇒ 宽度 = forwardDist + 10 ⇒ forwardDist = 宽度 - 10。
S.WIDEN_MIN = 25
S.WIDEN_MAX = 99
S.WIDEN_STEP = 5
S.WIDEN_DEFAULT = 40
S.widenWidth = S.WIDEN_DEFAULT

--- 滑动条的**档位表**（1-based）。用户给的区间是 `25-99、step=5`，
---   按 5 递增到 95，再把 99 作为最后一档补上 ⇒ 共 **16 档**：
---     1→25  2→30  …  15→95  16→99
---   滑动条控件（`builtin.Slider`）的 `value / min / max` 都是**档位下标**（1-based），
---   见 gui/main/script_param_util.tl:312-331 的用法（`getIndex1OfValue`）。
S.widenSteps = {}
do
	-- ⚠️ 上界必须写 `WIDEN_MAX - 1`（即 98）：99 本身**不在 5 的步长网格上**，最后单独补。
	--    早先误写成 `w < WIDEN_MAX - WIDEN_STEP`（= `w < 94`）⇒ 循环在 90 就退出，
	--    **95 这一档被整个漏掉**（表格只有 25..90 + 99 共 15 项），玩家永远选不到 95、
	--    而 95 会被 clampWidenWidth 吸附到 99。单测 tests/test_state.lua「宽度档位表」锁死此项。
	local w = S.WIDEN_MIN
	while w <= S.WIDEN_MAX - 1 do
		S.widenSteps[#S.widenSteps + 1] = w
		w = w + S.WIDEN_STEP
	end
	S.widenSteps[#S.widenSteps + 1] = S.WIDEN_MAX
end

--- 把任意数值吸附到**档位表里最近的**那一档。**纯函数** ⇒ 可离线单测。
--   滑动条本身只会给合法档位，这里再夹一层：引擎参数 / 手改状态 / 旧存档都不会越界。
--   ⚠️ 不能写成"round((v-min)/step)*step+min 再夹到 [25,99]" —— 那样 v=98 会先算出 100，
--      再被夹成 99；而 v=97 落到 95，于是"97~99 三个输入映射到两个输出"，
--      与档位表（15 档 + 99）**不对齐** ⇒ 滑动条手柄位置会跳。以表为准即可。
function S.clampWidenWidth(w)
	local v = tonumber(w)
	if v == nil then return S.WIDEN_DEFAULT end
	local best, bd = S.WIDEN_MIN, nil
	for i = 1, #S.widenSteps do
		local d = math.abs(S.widenSteps[i] - v)
		if bd == nil or d < bd then bd, best = d, S.widenSteps[i] end
	end
	return best
end

--- 宽度格数 → 滑动条档位下标（1-based）。**纯函数** ⇒ 可离线单测。
function S.widenIndex(w)
	local v = S.clampWidenWidth(w)
	for i = 1, #S.widenSteps do
		if S.widenSteps[i] == v then return i end
	end
	return 1
end

--- 滑动条档位下标（1-based）→ 宽度格数。**纯函数** ⇒ 可离线单测。
function S.widenFromIndex(i)
	local k = math.floor(tonumber(i) or 1)
	if k < 1 then k = 1 end
	if k > #S.widenSteps then k = #S.widenSteps end
	return S.widenSteps[k]
end

--- 宽度格数 → 车站脚本的 forwardDist。**纯函数** ⇒ 可离线单测。
function S.widenForwardDist(w)
	return S.clampWidenWidth(w) - 10
end

--- 每次"有效改动" +1（窗口订阅它来重渲染）。
--   ⚠️ 必须声明在**所有使用者之前**：本文件里 noteToolInUse / clearToolEvidence 等
--      函数都会调它，而 Lua 的 local 作用域只从声明处往后 ⇒ 放到文件末尾的话，
--      那些函数会静默取到全局 `touch`（nil）并在调用时报错。
local function touch()
	S.rev = S.rev + 1
end
S.touch = touch

--- 下拉候选项。tracks = {path, label}；platforms = {path, label, span}
S.tracks = {}
S.platforms = {}

-- ===== 工具槽（★ rev 86 从 3→6，★ rev 88 再 +copy2 = 7 个） ================
--
-- 槽名同时是 `makeRecipe` 的 mode、`noteToolInUse` 的入参、`actionHeld` 的键 —— **单一来源**。
--   insert  插入 · replace 替换 · remove 移除 · module 替换（单模块）
--   copy    车站复制   · widen  宽度上限修改 · copy2 车站复制（第二种）
--
-- ★ 为什么没有窗口的工具（copy / widen / copy2）也必须在表里：
--   窗口的开关判据是"此刻手持哪个工具"（`activeTool`）。若某槽不在表里，
--   玩家从「插入」切到它时，挂载表里 insert 的**卸载事件**可能没送到
--   （rev 79 实测过这个现象）⇒ `activeTool` 会一直返回 "insert" ⇒ **参数窗口关不掉**。
--   七个槽一视同仁之后，任一时刻至多一个为真，切换即换人（`noteActionMount` 会清其它槽）。
--   ★ rev 90：删第一种复制（copy 槽）⇒ 六槽（"车站复制"= copy2）。
local TOOL_SLOTS = { "insert", "replace", "remove", "module", "widen", "copy2" }
S.toolSlots = TOOL_SLOTS

--- slot 是否是我们认识的工具槽（纯函数）。
local function isToolSlot(slot)
	for i = 1, #TOOL_SLOTS do
		if TOOL_SLOTS[i] == slot then return true end
	end
	return false
end

--- 造一张"以全部工具槽为键"的表（初始值统一给 `init`）。
local function slotsTable(init)
	local t = {}
	for i = 1, #TOOL_SLOTS do t[TOOL_SLOTS[i]] = init end
	return t
end

--- 运行时（**仅回落路径**用，rev 67 起主判据是 `S.actionHeld`）：
---   wrapper recipe **渲染时**给自己那一槽的帧计数 +1。
--    ★ 必须**分开两个工具各存一个**：两个菜单条目都会各自渲染一个 wrapper，
--      若共用一个计数，后渲染的那个会把前一个的进度覆盖掉。
--    ⚠️ React GUI 只在状态变化时重渲染 ⇒ 这个计数**不是**每秒 60 次的"帧"，
--       静止手持时几乎不推进（实测停在同一个值）。**不要**再把它当存活证据。
S.ui = { frames = slotsTable(0) }
-- 单槽布尔（"这个条目的 isActive 标记"），六个槽都在
for i = 1, #TOOL_SLOTS do S.ui[TOOL_SLOTS[i]] = false end

--- 工具侧 wrapper recipe **渲染时**调用：声明"本工具的菜单条目此刻在渲染"（帧计数 +1）。
--
--   ⚠️⚠️ rev 66 订正：这里**只允许由 wrapper recipe 的渲染函数调用**！
--   曾经在 wrapper 里额外注册了一个 `react.onStep(function() noteToolAlive(slot) end)`
--   想让它"每帧都推进"，结果那正是"**退出车站配置也不关窗口**"的元凶：
--   引擎没有注销 `onStep` 的接口，那个回调一旦注册就**永不停止** ⇒ 条目早就卸载了
--   计数还在每帧 +1 ⇒ 判据恒真 ⇒ 窗口永远收不掉。
--   实测日志的铁证：两个槽的计数**永远相等**（`insert=830 replace=830`，
--   一路恒等地涨到 `4574/4574`）—— 说明它俩都被同一批"永久心跳"推着走，
--   与"哪个条目在渲染"毫无关系。
--   ⇒ 现在这条心跳只服务**回落路径**（世界动作挂载表没接上时），
--     频率 = 菜单条目的**真实渲染频率**。
--
--   ★★★ rev 67 实测订正（关键）★★★
--     这条"帧计数 = 存活"的判据建立在**错误前提**上：React GUI **不按帧渲染**，
--     只在状态变化时重渲染。玩家手持工具静止不动时，菜单条目的 wrapper 几乎不被
--     调用 —— 实测日志里帧计数**停在 1/1 一动不动**，而调用方的时间窗口是 0.15 秒
--     ⇒ 一秒里 85% 的时间被判"已卸载" ⇒ 窗口开了又关，
--     正是玩家报的「打开插入之后，设置窗口闪一下就消失了」。
--     ⇒ 主判据已换成**事件驱动**的 `S.actionHeld`（见下），本条仅供兜底；
--        它**永远不该**再被当成"手持工具"的证据。
--
--   ★ 为什么当初是"帧计数"而不是"时间戳 + 心跳超时"（2026-10-12 rev 62 用户报"闪一下"）★
--   旧做法是 `beat = os.clock()` + 判据 `now - beat < 0.3`，有两个硬伤：
--     ① **切分页会闪窗口**：点「站台/轨道/建筑」时，本分页的条目会多渲染一两帧
--        （React 卸载前的最后一次渲染 / 引擎重建菜单）⇒ 时间戳被刷新 ⇒
--        之后整整 0.3 秒都被当作"工具仍在手持" ⇒ 窗口被重新 add / 重新可见
--        ⇒ 玩家看到"点别的分页时闪一下这个窗口"。
--     ② 拿不到"帧率"的可靠假设：0.3 秒在高帧率下是 ~18 帧、低帧率下可能只有 2~3 帧，
--        超时窗口既可能误杀"真的手持"、又可能放过"刚停渲染"。
function S.noteToolAlive(slot)
	if not isToolSlot(slot) then return end
	local f = S.ui.frames
	f[slot] = (f[slot] or 0) + 1
end

--- 帧采样：把"帧计数之差"翻译成"上一帧哪些工具的条目还在渲染"。
--   ★ 纯函数（前后两次采样 + `miss` 累积表都由调用方持有）⇒ 可离线单测。
--   ★ 与帧率无关：引擎只要还在渲染该条目，计数就一定推进（哪怕 5 fps）。
--
--   `miss` = 上一次采样返回的"连续未推进次数"表；调用方每帧把它原样传回来。
--   `tol`  = 容忍几次"没推进"仍算存活（0 = 停渲染立刻归零，rev 62 的严格版）。
--
--   ★★ 为什么需要 `tol`（2026-10-12 rev 64 实测）★★
--   工具侧 wrapper 的 `onStep` 与窗口插件侧 `onStep` **不保证严格同频**：
--   实测日志（用户报"切回分页不再重新弹窗"）里出现
--     `窗口工具：insert（帧计数 insert=6241 replace=6241）`
--     `窗口工具：nil  （帧计数 insert=6241 replace=6241）`   ← 同一次计数、隔一步就判死
--   ⇒ 一帧内被采样两次时，第二次"差值=0"被误判成"工具已放开" ⇒ heldFrames 归零
--     ⇒ 窗口反复开合/干脆打不开。
--   `tol = 1` 让这种"隔一步没推进"不再算死；真正的放开也只晚 1 步（无闪烁，见 rev 62）。
function S.sampleFrames(prev, cur, miss, tol)
	local alive, out = slotsTable(false), slotsTable(0)
	local m = (type(miss) == "table") and miss or {}
	local limit = tonumber(tol) or 0
	for i = 1, #TOOL_SLOTS do out[TOOL_SLOTS[i]] = limit + 1 end
	if type(prev) ~= "table" or type(cur) ~= "table" then return alive, out end
	for i = 1, #TOOL_SLOTS do
		local slot = TOOL_SLOTS[i]
		local a = tonumber(prev[slot]) or 0
		local b = tonumber(cur[slot]) or 0
		local n = (b > a) and 0 or ((tonumber(m[slot]) or 0) + 1)
		out[slot] = n
		alive[slot] = (n <= limit)
	end
	return alive, out
end

--- `sampleFrames` 的严格版（tol = 0）：完全不推进即判死。保留给"要 1 步收敛"的场合。
function S.aliveFromFrames(prev, cur)
	local alive = S.sampleFrames(prev, cur, nil, 0)
	return alive
end

--- ★★ 时间窗口版存活判定（rev 65）—— **免疫"一帧内被采样多次"** ★★
--
--   ★ 为什么必须换掉"差值"判据（2026-10-12 rev 65 实测取证）★★
--   游戏日志（用户报"直接进车站编辑页也没有窗口了"）里出现成对的记录：
--     `窗口工具：insert（帧计数 insert=22 replace=22）`
--     `窗口工具：nil   （帧计数 insert=22 replace=22）`   ← **同一个计数、结论相反**
--   ⇒ 插件的 `react.onStep` 回调**一帧内被引擎调用了两次**：
--     第一次看到计数 21→22 推进（判活），第二次看到的还是 22（判死）。
--   ⇒ `heldFrames` 每帧被清零 ⇒ 永远攒不够 `OPEN_FRAMES` ⇒ 窗口再也不弹。
--   ⚠️ 注意这**不是**"多 handler 并存"（日志里 `handler 注册 #1` 只出现一次）——
--      就是单个回调被调多次。所以仲裁救不了它，`tol` 容错也只是"够用"而非"正确"。
--
--   正解：**判据改成"帧计数最后一次推进距今多久"**。这个量是**幂等**的 ——
--   同一帧内调用 1 次还是 5 次，读到的都是同一个值（推进那一刻的时间戳），
--   与调用次数、调用时机、帧率统统无关。
--
--   `lastAt`  = 各槽"帧计数最后一次推进"的时刻（秒，由 `noteAdvance` 维护）
--   `now`     = 当前时刻（秒，调用方用单调时钟取）
--   `window`  = 存活窗口（秒）：计数器停推进超过这么久 ⇒ 认定条目已卸载
--   纯函数 ⇒ 可离线单测（见 tests/test_state.lua）。
function S.aliveFromAdvances(lastAt, now, window)
	local alive = slotsTable(false)
	if type(lastAt) ~= "table" then return alive end
	local t = tonumber(now)
	local w = tonumber(window)
	if t == nil or w == nil then return alive end
	for i = 1, #TOOL_SLOTS do
		local slot = TOOL_SLOTS[i]
		local a = tonumber(lastAt[slot])
		if a ~= nil and (t - a) <= w then alive[slot] = true end
	end
	return alive
end

--- 采样时"顺手刷新推进时刻"：计数比上次大（= 条目还在渲染）就把 `lastAt[slot]` 写成 `now`。
--   ★ **幂等**：同一帧内重复调用时，第二次因为 `prev` 已被更新 ⇒ `b > a` 为假 ⇒ 不重复刷新，
--     但第一次刷进去的时刻就是"刚刚"，`aliveFromAdvances` 照样判活。
--   ★ 返回**新的 `prev`**（调用方每帧原样传回来）。
function S.noteAdvance(lastAt, cur, prev, now)
	local out = slotsTable(0)
	if type(cur) ~= "table" then return out end
	local t = tonumber(now)
	for i = 1, #TOOL_SLOTS do
		local slot = TOOL_SLOTS[i]
		local b = tonumber(cur[slot]) or 0
		local a = 0
		if type(prev) == "table" then a = tonumber(prev[slot]) or 0 end
		if b > a and type(lastAt) == "table" and t ~= nil then lastAt[slot] = t end
		out[slot] = b
	end
	return out
end

--- 多个 `onStep` handler 共存时的仲裁（**纯函数**，可离线单测）。
--
--   ★★ 为什么会有这个问题（2026-10-12 rev 64 实测取证）★★
--   `react.useRef` 是 `callingRecipeCtx:declareRef()`（`react.lua:484-487`）——
--   **按 recipe 实例**存储。插件实例被重建（切分页 / GUI 重载）时会拿到全新的 ref
--   ⇒ `if not installed:get() then … react.onStep(…) end` 会**再注册一个** handler，
--   而旧实例的 handler 并没有被摘掉。实测日志的证据非常硬：
--     同一个帧计数 `6241` 被**连续两条** `窗口工具` 日志打印（先 insert 后 nil）
--     ⇒ 一帧内 `onStep` 被跑了两次 ⇒ 两个 handler 各自采样，抢同一个"差值"
--     ⇒ 第一个看到推进（判活）、第二个看到没推进（判死）⇒ 窗口开了立刻被关。
--
--   两个 handler 都对时无法"注销"，所以用**令牌仲裁**保证只有一个真正干活：
--     · `tick`  = 所有 handler 每次被调用都 +1 的共享计数（谁都会推进它）
--     · `seen`  = 当前生效者上一次被调用时的 tick
--     · `mine`  = 调用者自己是不是当前生效者
--   生效者若已随实例死掉（不再被调用），`tick - seen` 会持续变大 ⇒
--   在 `lim` 步之后由幸存者接管（留出容错，避免误抢）。
--   返回 `(active, steal)`：`active` = 本次该不该干活；`steal` = 是否顺带接管令牌。
function S.arbitrateHandler(tick, seen, mine, lim)
	local t = tonumber(tick) or 0
	local s = tonumber(seen) or 0
	local limit = tonumber(lim) or 0
	if mine == true then return true, false end
	if (t - s) > limit then return true, true end
	return false, false
end

--- 是否有我们的工具条目正在渲染（alive 表由 `aliveFromFrames` 产出）。
--   ⚠️ 不要再用 `S.ui.insert/replace` 做这个判断 —— 那两个标记只由 wrapper **渲染时**写，
--      unmount 时没人清回 false ⇒ 一旦用过本工具就永远是 true（rev 61 之前原版「设置」
--      窗口被我们无休止压制就是因为这个）。本函数只吃"帧计数推进"这个新鲜信号。
function S.anyAlive(alive)
	if type(alive) ~= "table" then return false end
	for i = 1, #TOOL_SLOTS do
		if alive[TOOL_SLOTS[i]] == true then return true end
	end
	return false
end

--- ★★★ 手持去抖计数器推进一步（**纯函数**，可离线单测）★★★
--
--   `hasTool` = 本帧 `tool ~= nil`；`cap` = 计数上限（**必须有限**）。
--   返回新的计数值：`hasTool` 时 +1（上限截断），否则 -1（下限 0）。
--
--   ★★★ rev 68 实测订正（关键）：没有上限的"净增/缓降"会让窗口**关不掉** ★★★
--   玩家报「切换到别的分页，窗口不消失」。日志铁证（最后一次采样）：
--     `窗口工具：nil（动作挂载 false/true，事件链=已接上，帧计数 10/10，step=4779 …）`
--   —— `tool` 已经变成 nil（**分页闸门确实生效了**），但窗口就是不收。
--
--   根因：窗口插件的 `heldFrames` 是"命中 +1 / 未命中 -1"的**无界**累加器。
--   手持期间插件 `onStep` 每帧都跑（≈60 次/秒）⇒ `heldFrames` 一路涨到 **4779**
--   （= 手持了约 80 秒）；而放开之后每帧只 **-1** ⇒ 要 ~4779 帧（≈80 秒）才会跌到
--   `OPEN_FRAMES` 之下 ⇒ 玩家看到的就是"窗口一直不消失"。
--   ⚠️ rev 65 起就埋着这个雷，只是那时主判据（时间窗口）会偶发把"真手持"判成
--      "已卸载"⇒ 计数根本涨不上去，雷没炸。rev 67 换上事件驱动（判据稳定）后，
--      计数第一次能连续累加 ⇒ 雷爆。
--
--   修法：**给计数加上限** `cap`（窗口传 `OPEN_FRAMES + 2`）。上限只比阈值高一点 ⇒
--   ① 手持期间照样能"扛住偶发一两帧 nil"（切换工具时旧动作先卸载、新动作后挂载的
--      空档）；② 真放开时最多 `cap` 帧就跌到 0 ⇒ 立刻收窗。
function S.advanceHeld(held, hasTool, cap)
	local h = tonumber(held) or 0
	local c = tonumber(cap) or 0
	if c < 0 then c = 0 end
	if hasTool == true then
		h = h + 1
		if h > c then h = c end
	else
		h = h - 1
		if h < 0 then h = 0 end
	end
	return h
end

--- ★★ 为什么不能只看 `S.ui.*`（2026-10-12 逐行取证）★★
--   原版把"本条目是否 active"作为 `params.isActive` 传给自定义动作 recipe ——
--   `ConstructionDefinitionItem` 里 `isActive = actionPresentState:old()`（construction.tl:413），
--   而 `actionPresentState` 的**初始值就是 `not isGamepadInputMode()`**（`:313`）
--   ⇒ **鼠标模式下每个条目一开始就是 true**；而唯一的复位点 `abortAction`（`:322-332`）
--   在 `not gamepadMode` 时**直接 return** ⇒ 鼠标模式下永远不复位。
--   ⇒ 我们的两个工具（同一分页里的两个条目）会**同时** isActive=true，
--     用它区分"手持哪一个"必然出错（这正是 rev 59 标题会串的原因）。
--   引擎真正的选中态是列表的 `refSelectedIndex`（`:759` `isActionActive = refSelectedIndex == listIndex`），
--   **只有列表组件拿得到，mod 侧够不着**。
--   ⇒ 改用：① 若两个标记**恰好只有一个**为真，说明引擎确实在区分（gamepad 模式）⇒ 直接采信；
--          ② 否则用"世界侧证据"——`builtin.Selector` 只在该工具的动作被引擎推上工具栈时
--             才存在（`bindActionFn` → `if refActiveDefinition == def then propagateActionFn`，
--             `:4708-4714`）⇒ 它的 `filter`/`onHover`/`onSelect` **只会被当前工具调用**；
--          ③ 还没有任何证据 ⇒ 回落菜单里的第一个条目（= 打开分页时自动选中的那个）。

--- 世界侧"确证在用"的工具（"insert" | "replace" | nil）。见上方 ② 的说明。
--   ⚠️ 它只是**回落证据**，不是主判据 —— 鼠标模式下两个工具的世界回调会被
--      引擎同时触发（实测日志里它隔帧交替），所以它自己不可靠。主判据见下面的"探针"。
S.toolEvidence = nil

-- ===== ★★ 世界动作挂载表（2026-10-12 rev 67）★★ ==============================
--
-- 「此刻手持哪个工具」这一版换成**事件型**判据。前五版（rev 62~66）的信号全部废弃，
-- 逐条留证（都是游戏日志里实测到的，不是推测）：
--
--   ① `params.isActive`（`construction.tl:413 isActive = actionPresentState:old()`）
--      —— `actionPresentState` 初值 = `not isGamepadInputMode()`（`:313`），
--      鼠标模式下对**每个**条目都是 true；唯一的复位点 `abortAction`（`:315-333`）
--      在 `not gamepadMode` 时直接 return（`:321-323`）⇒ 鼠标模式下永远是 true。
--      实测日志：`isActive=true/true`。**判不出是哪一个。**
--   ② 世界侧回调（filter / onHover / onSelect）—— 鼠标模式下两个动作的 Selector
--      同时活着，两个 `filter` 每帧都被调用、互相覆盖 ⇒ 实测日志里"世界侧证据"
--      隔帧交替（`replace` / `insert` / `replace` / `insert`…）。**判不出是哪一个。**
--   ③ 帧计数 / 时间窗口（"条目还在渲染吗"）—— ★ rev 67 实测彻底证伪 ★
--      它建立在"wrapper recipe 每帧都会被调用"这个**错误前提**上。事实是：
--      React GUI **只在状态变化时重渲染** —— 玩家手持工具静止不动时，菜单条目的
--      `recipe` 几乎不被调用。实测日志里帧计数**停在 1/1 不动**，而窗口代码用的
--      时间窗口是 0.15 秒 ⇒ 一秒里有 85% 的时间被判"已卸载" ⇒ 窗口开了又关。
--      ★★ 这正是玩家这一轮报的「打开插入之后，设置窗口闪一下就消失了」★★
--      （日志原文：`窗口工具：insert（帧计数 1/1）→ 窗口：打开` 紧接着就是
--        `窗口工具：nil（帧计数 1/1）→ 窗口：关闭` —— **同一个帧计数、结论相反**。）
--      另有一个致命污染源：工具侧 wrapper 里额外注册的 `react.onStep` 心跳
--      **永不被摘掉**（引擎没有注销接口）⇒ 计数永久推进 ⇒ 永远判活 ⇒ 窗口永不关
--      （实测：两槽计数从 2/2 一路恒等地涨到 4574/4574）。rev 66 已删掉那个心跳。
--   ④ `debug.getupvalue` 借引擎闭包拿 `listRef` / `listIndex` / `tabId`（rev 66）——
--      日志实测 `[ASE] 窗口探针：装入失败（no-debug-lib）`：**mod 脚本的沙盒里
--      没有 `debug` 库**（引擎自己用得了 `os.clock`，见 `gui/main/builtin.lua:317`，
--      但 `debug` 不在 mod 的全局表里）⇒ 该方案在本平台上**根本无法生效**，已删除。
--
-- ⇒★★ 正解：判据换成**事件**，而不是"频率" ★★
--
--   引擎把"当前生效的动作"挂到工具栈上，而这件事**只在切换时发生**，形态是
--   "卸载旧的 + 挂载新的"，两个都是明确事件：
--     · `construction.tl:4710-4714`（列表 API 的 `bindActionFn`）：
--           actionFnMap[def] = {fn, key2}
--           if refActiveDefinition:get() == def then propagateActionFn(def) end
--       ⇒ **只有"当前生效的那个定义"的动作会被 propagate** —— 这正是引擎自己的
--         `isActionActive` 语义（`:759`：`refSelectedIndex:get() == listIndex`）；
--     · `react.lua:599-609` 的 `useAction` 在动作变化时先 `oldApi.unbindAction(selfRef)`；
--     · 建造工具在工具栈里**只有一个 entry**（`construction.tl:4868` push 一次）
--       ⇒ **任一时刻至多一个工具的"世界动作"挂着**（两个不可能同时挂着）；
--     · key2 变化时工具栈会置 `discardNodeIdentity`（`builtin.lua:1172-1174`）
--       ⇒ 旧动作组件**必然 unmount**、新动作组件**必然 mount**。
--
--   而那个动作 fn（`construction_react_util.tl:1356` 里的 `actionFn`）是基础 recipe
--   通过 **`params.setActionFn(actionFn, key2)`**（`:1434`）交出去的 —— 这份 `params`
--   正是 `bg_editor_tool.script.lua` 转交给原版 recipe 的那个表，**我们可以包一层**：
--   在包出来的动作 fn 里调 `react.onMount` / `react.onUnmount`，就得到一个
--   **事件驱动、与帧率/渲染频率完全无关**的"我是不是当前工具"信号。
--   ⇒ 落在 `S.actionHeld`（本文件的 `noteActionMount` / `noteActionUnmount`）。
--
--   ⚠️ 仍然保留"**从没见过真就绝不判假**"的闸门（`actionHeldSawTrue`）：万一引擎
--      版本的挂载事件不再触发，我们不会因此**永远打不开窗口**，而是退回老路径。
--   ★ 另外保留一道**既不依赖 debug、也不依赖事件**的闸门：分页 tab 可见性
--     （`api.gui.byId.isVisible(tabId .. ".tab")`，见下面的 `setPageProbe`）——
--     每帧可查、便宜、且专治"切分页 / 退出车站配置"时窗口该收未收。

--- 所有工具槽 = 文件上半部的 `TOOL_SLOTS`（★ rev 86 起是六个：插 / 替 / 移 / 单模块替换
---   / 车站复制 / 宽度上限修改；rev 88 曾短暂七槽——第一/第二种复制并存，rev 90 删第一种
---   后回到六槽，"车站复制"= copy2）。定义上移了 —— `noteToolAlive` 等函数要用到它，
---   而 Lua 的 local 只在声明点之后可见（本项目已因此踩过两次坑）。

--- 本槽的"世界动作"此刻是否挂在工具栈上（`noteActionMount` / `noteActionUnmount` 维护）。
S.actionHeld = slotsTable(false)

--- 是否**见过**"挂载"事件为真 —— "从没见过真就绝不判假"的闸门。
---   ⚠️ 只增不减：一旦观察到引擎真的会发挂载事件，之后"全槽都没挂载"就是可信结论。
S.actionHeldSawTrue = false

--- slot 是否是我们认识的工具槽（纯函数）—— 定义见文件上半部。

--- 工具侧包的"世界动作 fn"被引擎**挂载**时调用（= 本槽就是当前生效的那个工具）。
--   ★ 幂等：同一个工具连续渲染会被多次调用，重复置真无害。
--   ★ 顺手清掉**其它**槽：建造工具在工具栈里只有一个 entry（`construction.tl:4868`）
--     ⇒ 各工具的"世界动作"不可能同时挂着。这样即使某次 `onUnmount` 因为
--     引擎实现差异没送到，也不会卡在"多个都真"这种无法裁决的状态。
function S.noteActionMount(slot)
	if not isToolSlot(slot) then return end
	for i = 1, #TOOL_SLOTS do
		local s = TOOL_SLOTS[i]
		if s ~= slot and S.actionHeld[s] then S.actionHeld[s] = false end
	end
	if not S.actionHeld[slot] then
		S.actionHeld[slot] = true
		touch()
	end
	S.actionHeldSawTrue = true
end

--- 工具侧包的"世界动作 fn"被**卸载**时调用（= 本工具已经不再生效）。
function S.noteActionUnmount(slot)
	if not isToolSlot(slot) then return end
	if S.actionHeld[slot] then
		S.actionHeld[slot] = false
		touch()
	end
end

--- 读挂载表。返回 `"insert"` / `"replace"` / `"remove"` / `nil` / `false`：
---   · 恰好一槽挂着             ⇒ 它（**引擎权威结论**）
---   · 全槽都没挂 **且见过真**   ⇒ **nil**（引擎明确没有动作在生效 ⇒ 窗口该收）
---   · 全槽都没挂 **但没见过真** ⇒ `false`（事件链可能没接上 ⇒ 交给回落路径，绝不误关）
---   · 多槽同时挂              ⇒ `false`（契约上不该发生；`noteActionMount` 已做防护）
---   ★ 纯读数（只读 `S.actionHeld` / `S.actionHeldSawTrue`，不碰 api）⇒ 有离线单测。
function S.runActionHeld()
	local held, count = nil, 0
	for i = 1, #TOOL_SLOTS do
		local s = TOOL_SLOTS[i]
		if S.actionHeld[s] == true then
			held = s
			count = count + 1
		end
	end
	if count == 1 then return held end
	if count > 1 then return false end
	if S.actionHeldSawTrue then return nil end
	return false
end

--- 有没有"见过挂载事件"（诊断用：日志里 `挂载=有/无`）。
function S.hasActionHeld()
	return S.actionHeldSawTrue == true
end

--- 诊断：三个"分页闸门"的**原始读数**（只读、不参与判定，异常一律吞掉）。
--   窗口日志里打出它，一眼就能看出"窗口收不住"卡在哪一层：
--     · `页=f(见过y)` ⇒ tab 可见性闸门认定"已切走"（闸门 ① 生效）；
--     · `页=t(见过y)` 却仍然要收窗 ⇒ 说明**换页时这个节点并没有变不可见**（闸门 ① 失灵）；
--     · `栈=f` ⇒ 建造工具确实在别的页（闸门 ② 生效）；
--     · `暂停=f` ⇒ 我们的子页被 TabWidget 暂停了（闸门 ③ 生效）。
--   `n` = 无法判定（没装 / 探测失败 / 从没见过真）。
function S.gateDiag()
	local function mark(v)
		if v == true then return "t" end
		if v == false then return "f" end
		return "n"
	end
	local p, k, z = nil, nil, nil
	pcall(function() p = S.runPageProbe() end)
	pcall(function() k = S.runStackProbe() end)
	pcall(function() z = S.runPauseProbe() end)
	-- ★ rev 70：世界心跳的"陈旧秒数"——切分页后引擎若停喂世界回调，
	--   这个数字会一路变大；配合 heartbeatStale 就能看出收窗是靠哪条路。
	local hb = "n"
	pcall(function()
		local clockOk, now = pcall(function() return os.clock() end)
		if clockOk and type(now) == "number" then
			local last = S.lastHeartbeatAt()
			if last ~= nil then hb = string.format("%.1fs前", now - last) end
		end
	end)
	return string.format("页=%s(见过%s) 栈=%s 暂停=%s 心跳=%s",
		mark(p), S.pageProbeSawTrue and "y" or "n", mark(k), mark(z), hb)
end

--- ===== 分页可见性闸门（**不依赖 debug 库**，见 bg_editor_tool 的 installPageProbe）=====
--
-- 「切分页不关窗、退出车站配置也不关窗」这半个问题**不需要**借 upvalue 就能解决：
-- 引擎的每帧回调里就有一句（`construction.tl:427-434`）
--     if not api.gui.byId.isVisible(params.tabId .. ".tab") then abort() end
-- 而 tabId 是可以**推出来**的（`construction.tl:4009` / `:4028` / `:4091`）：
--     menuId = "menu.construction." .. lower(menu)      -- 我们的分页属于 "MODULES"
--     tabId  = menuId .. "." .. category.category      -- 我们的 category = modules_editor
--     tab 节点 id = tabId .. ".tab"                      -- :2927
-- ⇒ "menu.construction.modules.modules_editor.tab"。
--
-- ⚠️⚠️ 但猜 id 有个**灾难性**的失败模式：id 猜错 ⇒ `isVisible` 恒为 false
--    ⇒ 若直接采信 ⇒ `activeTool` 永远返回 nil ⇒ **窗口永远打不开**。
-- ⇒ 所以这里加了"**没见过它为真，就绝不判假**"的闸门（`pageProbeSawTrue`）：
--      · 返回 true  ⇒ 记住"这个 id 是真的"，并采信；
--      · 返回 false ⇒ 只在**见过真**之后才采信（那才说明"分页确实切走了"）；
--      · 从没见过真 ⇒ 当作"无法判定"（nil）⇒ 完全不影响原有行为。
--   这样猜错 id 的代价 = 0（退化成 rev 65 的行为），猜对则白赚一个可靠判据。
S.pageProbe = nil
S.pageProbeSawTrue = false

--- 工具侧装入分页可见性探针（`fn()` 返回 true = 本分页此刻可见）。
function S.setPageProbe(fn)
	if type(fn) ~= "function" then return end
	S.pageProbe = fn
end

--- 跑分页探针。返回 true / false / nil（nil = 没装、探测失败，或"从没见过真"）。
function S.runPageProbe()
	if S.pageProbe == nil then return nil end
	local ok, res = pcall(S.pageProbe)
	if not ok or res == nil then return nil end
	if res == true then
		S.pageProbeSawTrue = true
		return true
	end
	if S.pageProbeSawTrue then return false end
	return nil
end

--- ===== 闸门 ②：工具栈的"当前建造分页"（rev 69 新增）=====
--
--   原版 `construction.ConstructionTool` 的 `getActiveVariant` 就是 `toolParam.tabKey`
--   （`gui/construction/construction.tl:5083-5084`），而 `tabKey` 由
--   `constructionMenuSetTab` 填成 `categories[targetIndex].id`
--   （`:4860-4886`；`addCategoryNew` 里 `id = string.lower(menu)` ⇒ MODULES = `"modules"`）。
--   ⇒ `getDefaultToolStackApi().getActiveTool()` 返回的第二个值就是"当前建造菜单在哪一页"。
--
--   ★ 为什么需要它：`tabId..".tab"` 那个节点可见性探针（闸门 ①）在"退出建造菜单"
--     时一定会变假，但**换页**时是否变假要由 C++ 的 TabWidget 决定 —— 不能只靠它一条。
--   闸门 ②：只要"建造工具在别的页"就是**确定的假**；只有在"建造工具在我们这页
--     或读不到"时才交给闸门 ① 与挂载表裁决。
--   ★ 同样带"没见过真就绝不判假"的保护（猜错 id 的代价 = 0）。
S.stackProbe = nil
S.stackProbeSawTrue = false

--- 工具侧装入"当前建造分页"探针（`fn()` 返回 true = 在我们这页）。
function S.setStackProbe(fn)
	if type(fn) ~= "function" then return end
	S.stackProbe = fn
end

--- 跑分页（工具栈）探针。语义与 runPageProbe 完全一致。
function S.runStackProbe()
	if S.stackProbe == nil then return nil end
	local ok, res = pcall(S.stackProbe)
	if not ok or res == nil then return nil end
	if res == true then
		S.stackProbeSawTrue = true
		return true
	end
	if S.stackProbeSawTrue then return false end
	return nil
end

--- ===== 闸门 ③：我们的子页被 C++ "暂停"了（rev 69 新增）=====
--
--   `builtin.TabWidgetChild` 用 `react.useChildPausedModes({[1]=false,[2]=false})`
--   （`gui/main/builtin.lua:303-324`）把两个子节点的"暂停模式"交给 C++ 的
--   BuiltinTabWidget 改写，**再被 C++ 读回去** ⇒ 非活动分页的整棵子树是被
--   **暂停**的，而 `react.onPausedChange`（`gui/main/react.lua:571-573`）正是这个
--   状态变化的官方回调。⇒ 我们内部任意一层注册 `onPausedChange` 都能拿到
--   "本分页被暂停/恢复"这个事件，**与可见性探针互为独立证据**。
--
--   ★ 独立价值：万一 TabWidget 隐藏非活动页用的是"暂停而非 setVisible(false)"，
--     闸门 ① 就永远读到 true（这正是本轮要排查的疑点）；闸门 ③ 则照样能变真。
S.pauseProbe = false        -- 上一事件报告"我们的子树被暂停"？
S.pauseSawUnpaused = false  -- 见过"未暂停"吗（"没见过真就绝不判假"）

--- 工具侧在 wrapper recipe 上下文中注册 `react.onPausedChange` 时调用。
function S.notePaused(paused)
	local p = (paused == true)
	S.pauseProbe = p
	if not p then S.pauseSawUnpaused = true end
	touch()
end

--- 跑暂停探针。返回 true（被暂停 ⇒ 本页不是活动页）/ false / nil（无法判定）。
function S.runPauseProbe()
	if not S.pauseSawUnpaused then return nil end
	if S.pauseProbe then return false end
	return true
end

--- ===== 世界心跳（rev 70：四条引擎侧信号全瞎后的兜底） =====
--
--   rev 69 的游戏日志给出了决定性结论：**切分页时，引擎对我们可读的四个信号
--   全部纹丝不动**——
--     ① tab 节点 isVisible 仍 true（C++ TabWidget 用"暂停子树"而非 setVisible）
--     ② 工具栈 variant 全程 "modules"（切页不更新 entry 的 tabKey）
--     ③ 世界动作不卸载（挂载表全程 true/false）
--     ④ onPausedChange 不冒泡到我们（整轮 0 次）
--   ⇒ "页=f 收窗"只发生在**整个退出建造菜单**时。
--
--   但日志里有一个活信号：世界侧回调（filter，每帧每实体被调）在用户切走后
--   **彻底停止**（07:18:32 后 locateColumn 零调用，而窗口又开了 2 分钟）。
--   `filter` 只被"当前生效工具"触发（rev 63 的世界侧证据原理）⇒
--   **"filter 很久没被调" = "我们的工具已经不是当前生效的那个"**。
--
--   ★ 误关是安全的（自愈）：心跳判据只把"手持"降级为"没手持"⇒ 窗口收起；
--     工具其实还在手里时，任何一次 filter 调用都会让 activeTool 立刻重新
--     返回 insert/replace ⇒ heldFrames 重新攒到 OPEN_FRAMES ⇒ 窗口重开。
--     最坏情形 = 手持着工具发呆几秒窗口闪没、鼠标一回世界立刻回来。
--
--   ⚠️ noteWorldTick 由 filter（每帧每实体）调用 ⇒ **绝不 touch()**（那会
--      每帧 bump rev），只写字段 —— 一次赋值的开销，不能再多。
S.worldTickAt = nil   -- 工具侧世界回调最后被调的时刻（os.clock 口径）
S.guiTickAt = nil     -- 我们自己窗口的 GUI 交互最后被调的时刻（同口径）

--- 工具侧的世界回调（filter / onHover / onSelect）每帧调用。
function S.noteWorldTick(now)
	local ok, t = pcall(function() return tonumber(now) or os.clock() end)
	if ok and type(t) == "number" then S.worldTickAt = t end
end

--- 窗口侧的 GUI 交互（下拉变化 / 按钮点击）时调用 —— 用户正在操作窗口时
---   不希望窗口被"心跳过期"收走。
function S.noteGuiTick(now)
	local ok, t = pcall(function() return tonumber(now) or os.clock() end)
	if ok and type(t) == "number" then S.guiTickAt = t end
end

--- 最后一次心跳的时刻（两个来源取较新者）；从未有过 ⇒ nil。
function S.lastHeartbeatAt()
	if S.guiTickAt ~= nil and (S.worldTickAt == nil or S.guiTickAt > S.worldTickAt) then
		return S.guiTickAt
	end
	return S.worldTickAt
end

--- 心跳是否已过期。true = 过期（手持结论不可信，窗口该收）/ false = 新鲜 /
---   nil = 从未有过心跳（无法判定，绝不影响原有判定）。
---   纯读数 ⇒ 可离线单测。
function S.heartbeatStale(now, staleSec)
	local t = tonumber(now)
	if t == nil then return nil end
	local last = S.lastHeartbeatAt()
	if last == nil then return nil end
	local s = tonumber(staleSec) or 5
	return (t - last) > s
end

--- 工具侧的世界回调（filter / onHover / onSelect）调用本函数，声明"我(这个工具)正在被使用"。
--   ★ 只在**变化**时 touch()：filter 是每帧每实体都调的，不能无脑 bump rev。
--- 世界侧回调（filter / onHover / onSelect）报告"本工具正在被使用"。
--   ★ rev 78：开始接受 `"remove"` —— 背景是用户反馈"手持移除工具时参数窗口还开着"：
--     以前这里只认 insert/replace，移除的证据被丢掉 ⇒ 回落路径仍认为手持的是上一个
--     工具 ⇒ 窗口不收。现在三槽一视同仁，`activeTool` 能给出 "remove"，
--     窗口插件据此**关掉**参数窗口（移除没有参数）。
function S.noteToolInUse(tool)
	if not isToolSlot(tool) then return end
	if S.toolEvidence == tool then return end
	S.toolEvidence = tool
	touch()
end

--- 工具全部放开时清掉证据（由窗口插件在"没有工具在手持"时调用），
--   否则下次打开分页会沿用上一轮的旧标题。
function S.clearToolEvidence()
	if S.toolEvidence == nil then return end
	S.toolEvidence = nil
	touch()
end

--- 此刻真正手持的工具槽（"insert" | "replace" | nil）。
--   ★ 入参 `alive` = 帧采样结果（"哪些工具的条目还在渲染"），**仅回落路径用**。
--   ★ 为什么是纯函数式的（状态靠入参传进来）：窗口每帧都要问一次，
--     而这里一旦算错就表现为"窗口该开不开 / 标题写错 / 切分页闪一下"，
--     属于只有游戏里才看得见的 bug ⇒ 判定逻辑尽量做成纯读数、在单测里钉死。
--
--   判据顺序（rev 67 定稿）：
--     ⓪ **分页闸门**（`runPageProbe`）：本分页 tab 已不可见 ⇒ 立刻"没手持"。
--        既不依赖 debug、也不依赖事件，每帧可查 ⇒ 专治"切分页 / 退出车站配置不关窗"。
--        猜错 tabId 时它只会返回 nil ⇒ 对结果零影响。
--     ① **世界动作挂载表**（`runActionHeld`）：引擎把当前生效动作挂上/摘下工具栈，
--        我们在包的"世界动作 fn"里收这两个事件 ⇒ **事件驱动、与帧率/渲染频率无关**。
--        挂上了就完全采信（明确 nil = 引擎说没有动作在生效 ⇒ 立刻收窗口）。
--     ② 兜底：挂载事件从没见过真 / 结论含糊时才走。
--        —— 就是 rev 62~65 的老逻辑（帧计数 + 世界侧证据 + isActive 单点 + 默认第一项），
--           已知"偶尔认反工具、判活收不住"（rev 67 实测证伪：React GUI 不按帧渲染），
--           所以只当最后一道保险，日志里会标出来。
function S.activeTool(alive)
	if type(alive) ~= "table" then alive = {} end

	-- ⓪ 分页闸门：引擎说本分页已经不在 ⇒ 立刻"没手持"。
	--    ★ 猜错 tabId 时它只会返回 nil ⇒ 完全不影响后续判定（见 runPageProbe 的闸门）。
	if S.runPageProbe() == false then return nil end

	-- ⓪b 建造菜单当前所在的"页"（工具栈 variant）不是我们这页 ⇒ 立刻"没手持"。
	--    ★ rev 69：这条专治"换页"——闸门 ① 只在 C++ 把非活动页 setVisible(false) 时
	--      才有效，而它若只是"暂停"该子树，① 会一直读到 true。
	if S.runStackProbe() == false then return nil end

	-- ⓪c 我们的子页被 C++ 暂停了（TabWidget 对非活动页的官方机制）⇒ 立刻"没手持"。
	if S.runPauseProbe() == false then return nil end

	-- ===== ① 世界动作挂载表（rev 67 主判据）：有明确结论就完全采信 =====
	local t = S.runActionHeld()
	if t ~= false then
		-- 顺手把正确结论记进证据表：万一挂载事件链断掉（引擎版本变化），
		-- 回落路径是从"上一帧的正确值"起步的，而不是从"默认第一项"。
		if t ~= nil then S.toolEvidence = t end
		return t
	end

	-- ===== ② 以下为回落路径：挂载事件没见过真 / 结论含糊 =====
	-- 2-remove) ★ rev 78（rev 86 推广到六个槽）：手持**没有参数窗口**的工具
	--   （移除 / 车站复制 / 宽度上限修改）时，插 / 替两条目的帧计数都不会推进
	--   （它们是另外的 recipe）⇒ 下面 2a 会直接判"没手持"。
	--   所以先看世界侧证据：它若不是 insert/replace ⇒ 就是那个工具。
	--   ⚠️ 证据表是**随手持条目更新**的（noteToolInUse 由 filter/onHover/onSelect 调），
	--      切回插入/替换时会被立刻改回去 ⇒ 不会粘住。
	local ev = S.toolEvidence
	if ev ~= nil and ev ~= "insert" and ev ~= "replace" then return ev end

	-- 2a) 一个条目都没在渲染 ⇒ 本分页没打开 / 已切走 ⇒ 放开
	local on = {}
	for i = 1, #TOOL_SLOTS do
		local s = TOOL_SLOTS[i]
		if alive[s] == true then on[#on + 1] = s end
	end
	if #on == 0 then return nil end
	-- 2b) 只有一方在渲染 ⇒ 直接采信（gamepad 模式下引擎确实只点亮一个）
	if #on == 1 then return on[1] end
	-- 2c) 多个条目都在渲染（鼠标模式的常态，同一分页的条目都会渲染）⇒ 用世界侧证据
	if ev ~= nil then return ev end
	-- 2d) 引擎若恰好只点亮了一个 isActive 标记（gamepad 模式）⇒ 采信它
	local uiOn = {}
	for i = 1, #TOOL_SLOTS do
		local s = TOOL_SLOTS[i]
		if S.ui[s] == true then uiOn[#uiOn + 1] = s end
	end
	if #uiOn == 1 then return uiOn[1] end
	-- 2e) 还没有任何证据 ⇒ 回落菜单第一个条目（打开分页时默认选中的那个）。
	--     ⚠️ 这一条已知会"认反工具"（玩家实测），所以挂载表可用时永远不会走到这里；
	--        它只为"事件链完全没接上"的极端环境保留一个能用的窗口。
	return "insert"
end

--- 工具槽 → 窗口标题的翻译键（2026-10-12 用户需求 4：标题要区分工具）。
--   · "insert" → 「插入」 · "replace" → 「替换」 · 拿不到工具时回落通用标题。
--   纯函数，便于离线断言 —— 标题是玩家最先看到的东西，写错很显眼。
function S.toolTitleKey(tool)
	if tool == "insert" then return "ase_win_title_insert" end
	if tool == "replace" then return "ase_win_title_replace" end
	-- ★ rev 86：单模块替换有自己的标题（用户要求「设置窗口标题改为『替换（单模块）』」）。
	--   车站复制 / 宽度上限修改**没有设置窗口**，永远走不到这里，回落通用标题即可。
	if tool == "module" then return "ase_win_title_module" end
	-- ★ rev 86：宽度上限修改工具的窗口标题 —— 用户只给了「工具标题」的文案，
	--   没单独给窗口标题 ⇒ **直接复用工具名**（不自己编一套词，符合"文案唯一来源"约定）。
	if tool == "widen" then return "ase_tool_widen_name" end
	return "ase_win_title"
end

--- 工具槽 → 窗口里「类型」那一行的标签键（2026-10-12 rev 61，还原旧版面板的
---   「插入类型 / 替换类型」）。回落 "insert" —— 插入是六个工具里的第一个。
function S.kindLabelKey(tool)
	if tool == "replace" or tool == "module" then return "ase_kind_label_replace" end
	return "ase_kind_label_insert"
end

--- ★ rev 86：这个工具**有没有参数窗口**。
--   · 插入 / 替换 / 替换（单模块）—— 有（类型 + 资产下拉 [+ 长度模式]）；
--   · 宽度上限修改 —— 有（只有一条「宽度上限」滑动条）；
--   · 移除 / 车站复制 —— **没有**（用户需求：车站复制「设置窗口：无」）。
--   窗口插件与 toolTitleKey 共用这一个真值 —— 单一来源，免得两处判据漂移。
function S.hasParamsWindow(tool)
	return tool == "insert" or tool == "replace" or tool == "module" or tool == "widen"
end

--- 玩家手动关掉了独立窗口（本次手持期间不再自动弹；放开工具后由窗口插件复位）。
S.windowDismissed = false

--- 手持本工具时是否压住原版「设置」窗口。
--   我们零参数时它本不该出现，但 range mod 会把 `hasEntityParams()` 顶成 true
--   ⇒ 窗口会带着「设置」标题冒出来却是空的。用公开 API + 稳定 id 压住它，
--   一旦游戏内表现异常可一键关掉（改 false 即可，不必改别的代码）。
S.suppressNativeSettingsWindow = true

--- 原版建造参数窗口的 id（gui/construction/construction.tl:175 的常量，稳定）。
S.NATIVE_SETTINGS_WINDOW_ID = "menu.construction.params.react"

--- 本工具独立窗口的 id（同时也是 `addSingletonWindow` 的键来源 —— 必须是我们自己的
---   recipe，共用别人的 recipe 会在两个 mod 都开窗时把对方的窗口顶掉）。
S.ASE_WINDOW_ID = "ase.editor.window"

-- （touch 的定义已上移到 S.rev 之后 —— 见那里的注释。）

-- ===== 技术短名（UI 侧兜底；剥掉 .module / .street_template 等后缀） ==========
local function shortLabel(path)
	local s = tostring(path or "")
	local tail = s:match("([^/]+)$") or s
	return (tail:gsub("%.[%a_]+$", ""))
end

--- 括号形态跟随语言（用 mod 自己的串 `ase_era_suffix`：zh 全角 / en 半角）。
--   取不到 / 拿回键名 ⇒ 回落半角。整段 pcall：UI 侧异常会打断建造菜单。
local function eraSuffix(tag)
	local fmt = " (%s)"
	pcall(function()
		local s = _("ase_era_suffix")
		if type(s) == "string" and s ~= "" and s ~= "ase_era_suffix" then fmt = s end
	end)
	local ok, s = pcall(string.format, fmt, tag)
	if ok and type(s) == "string" then return s end
	return " (" .. tostring(tag) .. ")"
end

--- 第 i 项的首选后缀 = 年代区间（`1950 – 1990` / `– 1950` / `1990 –`）。
local function yearsTag(paths)
	return function(i)
		if ops == nil or ops.assetYears == nil or ops.rangeText == nil then return nil end
		local yrFrom, yrTo = ops.assetYears(paths[i])
		if yrFrom == nil then return nil end
		return ops.rangeText(yrFrom, yrTo)
	end
end

--- 第 i 项的兜底后缀 = 技术短名。
local function shortTag(paths)
	return function(i) return shortLabel(paths[i]) end
end

--- 这个下拉候选项在**当前年份**可用吗？
--   判定口径与游戏一致（见 bg_ops.isAvailableAtYear）：起始年份含、结束年份不含。
--   任何一环拿不到（没有 ops / 没登记年代 / 读不到年份）⇒ 返回 **true（不筛）**：
--   宁可多列几项，也绝不因为读不到信息就把玩家的资产藏起来。
local function availableNow(path)
	if ops == nil or ops.assetYears == nil or ops.isAvailableAtYear == nil then return true end
	local f, t = ops.assetYears(path)
	local y = S.yearFilter and S.yearFilter.year
	local ok, res = pcall(ops.isAvailableAtYear, f, t, y)
	if ok then return res ~= false end
	return true
end

--- 列表重建后尽量**保住玩家的当前选择**（纯函数）。
--   为什么需要：勾选/取消"仅可用"、或游戏年份推进，都会让候选表整体换血；
--   下标式选择如果不管，玩家会发现自己明明选着「标准铁轨」，
--   一筛选就悄悄变成了列表第 1 项 —— 而第 1 项可能是完全不同的资产。
--   做法：拿旧列表里选中的 path 去新列表里找，找到就返回新下标。
-- @return newIdx（integer）或 nil（找不到 ⇒ 交给调用方回落）
local function keepSelection(oldList, oldIdx, newList)
	local old = oldList and oldList[oldIdx]
	local oldPath = (type(old) == "table") and old.path or nil
	if type(oldPath) ~= "string" then return nil end
	for i, it in ipairs(newList or {}) do
		if it.path == oldPath then return i end
	end
	return nil
end
S.keepSelection = keepSelection

local function disambiguate(labels, paths)
	if ops == nil or ops.disambiguate == nil then return 0 end
	local ok, n = pcall(ops.disambiguate, labels, yearsTag(paths), shortTag(paths), eraSuffix)
	if ok and type(n) == "number" then return n end
	return 0
end

-- ===== 资源枚举 ==============================================================
--
-- ★★ 显示名策略（2026-10-11 用户需求："显示的应该跟随游戏语言"）★
--   以前下拉里显示的是**资源技术短名**（`simple` / `platform_cargo_era_a`），玩家看不懂。
--   现在改成**资源自己的本地化显示名**（`description.name`，引擎已按当前语言解析好）：
--     `standard` → 「标准铁轨」/「Standard Tracks」
--     `platform_passenger_era_b` → 「客运平台」（重名时补年代，见下）
--   名字来源与回落链：bg_ops.assetName() → bg_ops.trackLabel()/listPlatforms().label
--                     → shortLabel()（技术短名兜底）。全部在 bg_ops 侧 pcall，拿不到就回落。
--   ⚠️ 第三方 mod 的资产也走同一条路：它的资源若写了 description.name 就自动有名字，
--      没写就回落短名 —— 不会因为"某个 mod 格式不同"而崩或空白。
--
-- ★ 重名消歧：原版站台是按**类型**命名的 —— `platform_passenger_era_a/b/c`
--   三条资源的 `description.name` **一模一样**（都叫「客运平台」），只是可用年代不同
--   （0–1950 / 1950–1990 / 1990–0）⇒ 直接显示会撞出三条无法区分的项。
--   ⇒ 「同一个下拉里重名的项，补上可用年代区间」。
--   三段式判定在 `bg_ops.disambiguate`（纯函数，有离线单测）；这里只提供两个
--   环境/语言相关的钩子：后缀从哪来、括号长什么样。
local lastEnumKey = nil

--- 上次枚举的时刻。窗口**每帧**渲染，没有节流就会每帧去问一次资源仓库。
--   · 列表已经非空 且 非 force ⇒ 直接返回（正常路径，零开销）。
--   · 列表为空（资源仓库还没就绪 / 被别的 mod 影响）⇒ 最多每 2 秒重试一次。
--   · 工具侧（getDefinition）传 `force = true`，保持"每次重建菜单都刷新一次"的旧行为。
local lastEnumAt = -math.huge

-- ===== ★ rev 85：年份会随时间推进 ⇒ 列表必须跟着刷新 ==========================
--
-- 【用户实测反馈】勾了「仅可选择当前年份可用轨道/站台」后，游戏里时间一流逝、
--   新站台/轨道被解锁，**下拉框却一直还是打开窗口那一刻的内容**。
--
-- 病因：这份清单是 `ensureAssets` 枚举的，而它在"列表非空"时是**零开销直接返回**
--   （`if have and not force then return true end`）—— 只有菜单重建（工具侧 force）
--   或窗口重开才会重算。年份推进不触发其中任何一条 ⇒ 列表永远停在第一次枚举的年份。
--
-- 修法（两半，缺一不可）：
--   ① **变更检测**：`S.assetEpoch` 把"当前年份"变成一个可订阅的轻量值，窗口用
--      `useStepState` 订阅它；年份一变就换值 ⇒ 引擎重渲染窗口。没开年份筛选时
--      恒为 0（列表与年份无关 ⇒ 不做任何多余重渲染）。
--   ② **重筛路径**：重渲染时会调 `ensureAssets`（不 force），此时用 `yearRefilterNeeded()`
--      发现"年份变了" ⇒ 强制重筛一遍。
--   ★ 为什么重筛**不能**顺手调 `invalidateAssets`：那会让 bg_ops 全量重扫上千条街道模板
--     （见 listTracks 的缓存注释）。而年份**只影响筛选**，资源清单本身（menuCategory /
--     SPECIAL_EXCLUDES 两道）与年份无关 ⇒ 缓存留着，重筛只是"把已有的表再过一遍"，
--     几十微秒级；时间流速拉快时每年卡一下也就完全不存在了。
--
-- 年份轮询节流（秒）：`assetEpoch` 会被窗口**每步**调用，用它把引擎调用压到 4 次/秒；
--   年内的多次询问没有意义（年份不会变），但也不能不问。
local YEAR_POLL_INTERVAL = 0.25
local lastYearPollAt = -math.huge
local lastYearPollValue = nil
local lastYearPollFor = nil       -- 上次轮询时的开关状态（开关一变就不复用缓存值）

--- 「显示内容跟年份有关吗」的**轻量指纹**，专供窗口的 `useStepState` 订阅。
--   · 没开年份筛选 ⇒ 恒为 0；
--   · 开了 ⇒ 返回当前年份（年份推进 ⇒ 换值 ⇒ 引擎自动重渲染窗口）。
-- @param force 跳过节流缓存（离线单测用；窗口不要传）
function S.assetEpoch(force)
	if ops == nil or ops.currentYear == nil then return 0 end
	local enabled = (S.yearFilter ~= nil and S.yearFilter.enabled == true)
	if not enabled then
		lastYearPollValue, lastYearPollFor = 0, false
		return 0
	end
	local now = nil
	local okClock, t = pcall(function() return os.clock() end)
	if okClock and type(t) == "number" then now = t end
	if force ~= true and now ~= nil and lastYearPollFor == true
		and lastYearPollValue ~= nil and (now - lastYearPollAt) < YEAR_POLL_INTERVAL then
		return lastYearPollValue
	end
	if now ~= nil then lastYearPollAt = now end
	local ok, y = pcall(ops.currentYear)
	local v = (ok and type(y) == "number") and y or 0
	lastYearPollValue, lastYearPollFor = v, true
	return v
end

--- 需要"只重筛、不重枚举"吗？返回原因（"year" / "toggle"）或 nil。
--   ★ 判据刻意用 `enabled` 而不是 `active`：
--     `active` 只表示"开关开 + 读得到年份"，而**筛空回落**（列表被换成未筛那份）
--     恰恰要靠后续年份推进才能恢复 —— 用 active 会漏掉这种"回落态"。
--   顺带把"开关本身被改过"也算进来：万一 mod 参数能在不重建菜单的情况下变，
--   也不会出现"改了设置、列表照旧"这种最难查的现象。
local function refilterNeeded()
	if ops == nil then return nil end
	if S.assetsYear == nil then return nil end            -- 还没枚举过 ⇒ 走正常路径
	local enabled = (S.yearFilter ~= nil and S.yearFilter.enabled == true)
	if S.assetsFilterEnabled ~= enabled then return "toggle" end
	if not enabled then return nil end                   -- 不筛 ⇒ 列表与年份无关
	if ops.currentYear == nil then return nil end
	local ok, y = pcall(ops.currentYear)
	if not ok or type(y) ~= "number" then return nil end
	if y ~= S.assetsYear then return "year" end
	return nil
end

function S.ensureAssets(force)
	if ops == nil then return false end
	local have = (#S.tracks > 0) or (#S.platforms > 0)
	-- ★ rev 85：年份推进（或开关被改）⇒ 必须重筛，否则"时间流逝解锁的资产"
	--   永远进不了下拉。`refilter` 只决定"要不要清 bg_ops 的缓存"。
	local refilter, refilterWhy = false, nil
	if force ~= true and have then
		refilterWhy = refilterNeeded()
		if refilterWhy ~= nil then force, refilter = true, true end
	end
	if have and not force then return true end
	if not force and (os.clock() - lastEnumAt) < 2.0 then return have end
	lastEnumAt = os.clock()
	-- ★ 顺带让 bg_ops 的资源枚举缓存失效（2026-10-12 卡顿修复）：
	--   bg_ops 侧把 listTracks/listPlatforms 的结果缓存起来了（否则 `plan()` 每帧都会去
	--   全量遍历 streetTemplateRep —— 悬浮时直接掉帧）。这里正是"菜单重建、轨道集合
	--   可能变化"的唯一时机，所以在这里失效最合适。
	--   ⚠️ 单纯年份变化（refilter）**不**失效：资源集合与年份无关，只重筛（见上）。
	if not refilter and ops.invalidateAssets ~= nil then pcall(ops.invalidateAssets) end

	-- ★★ 2026-10-13 用户需求：mod 详情页的勾选项「仅可选择当前年份可用轨道/站台」
	--   （声明在 mod.json 的 params；读取通道与判定口径都在 bg_ops，见那边的长注释）
	--     · 勾选   ⇒ 按当前年份滤掉不可用资产；下拉**直接显示资产名**，不补年代后缀；
	--     · 不勾选 ⇒ 显示全部年份，命名规则与旧版**完全一致**（重名补年代区间）。
	--   ★ 每次都重新读（不缓存）：所以改完设置后，只要建造菜单重建一次就会生效。
	--     缓存反而会制造"改了没反应"这种最难查的问题。
	local yf = nil
	if ops.yearFilterState ~= nil then
		local okYf, v = pcall(ops.yearFilterState)
		if okYf and type(v) == "table" then yf = v end
	end
	if yf == nil then
		yf = { enabled = false, raw = nil, source = "unavailable", year = nil, active = false }
	end
	S.yearFilter = yf
	-- ★ rev 85：记下"这次用的是哪一年 / 哪个开关状态" —— 年份推进检测（refilterNeeded）的基准。
	--   必须在任何 return 之前落定，否则下次比较会对着一份过期的基准。
	if yf.year ~= nil then S.assetsYear = yf.year end
	S.assetsFilterEnabled = (yf.enabled == true)
	local active = (yf.active == true) and (yf.year ~= nil)     -- 真的要筛吗
	local fallbackTracks, fallbackPlats = false, false

	-- ① 轨道：按年份筛（未勾选时等价于原样收集）
	local rawTracks = ops.listTracks()
	local trackPaths, droppedTracks = {}, 0
	for _, p in ipairs(rawTracks) do
		if (not active) or availableNow(p) then
			trackPaths[#trackPaths + 1] = p
		else
			droppedTracks = droppedTracks + 1
		end
	end
	local trackLabels = {}
	for i, p in ipairs(trackPaths) do
		-- ★ 名字：本地化显示名优先，拿不到回落技术短名（与旧版一致）
		trackLabels[i] = (ops.trackLabel and ops.trackLabel(p)) or shortLabel(p)
	end

	-- ② 站台：同一套口径
	local list = ops.listPlatforms()
	local platformPaths, platformLabels, platformSpans = {}, {}, {}
	local droppedPlats = 0
	for _, item in ipairs(list) do
		if (not active) or availableNow(item.path) then
			platformPaths[#platformPaths + 1] = item.path
			-- item.label 已是本地化名（bg_ops 侧给好），兜底才用技术短名
			platformLabels[#platformLabels + 1] = item.label or shortLabel(item.path)
			platformSpans[#platformSpans + 1] = item.span or 1
		else
			droppedPlats = droppedPlats + 1
		end
	end

	-- ★ 空列表保护（工具必须始终可用）：
	--   万一按年份筛完一条都不剩（例如地图年份早于最早出现的轨道），
	--   就**回落成未筛**的列表 —— 宁可多给（年代就在名字里 / 列表里看得出），
	--   也不能让下拉变空、把工具变成砖头。轨道/站台各自独立回落。
	if #trackPaths == 0 and #rawTracks > 0 then
		trackPaths, trackLabels = {}, {}
		for i, p in ipairs(rawTracks) do
			trackPaths[i] = p
			trackLabels[i] = (ops.trackLabel and ops.trackLabel(p)) or shortLabel(p)
		end
		droppedTracks, fallbackTracks = 0, true
	end
	if #platformPaths == 0 and #list > 0 then
		platformPaths, platformLabels, platformSpans = {}, {}, {}
		for _, item in ipairs(list) do
			platformPaths[#platformPaths + 1] = item.path
			platformLabels[#platformLabels + 1] = item.label or shortLabel(item.path)
			platformSpans[#platformSpans + 1] = item.span or 1
		end
		droppedPlats, fallbackPlats = 0, true
	end

	-- 重名消歧（本地化名重复时补年代区间）
	--   ★ 勾选状态下**不做** —— 用户需求 3：「命名直接显示资产的名字，不进行改名」。
	--     （筛过之后同名项本就少了，再补年代与需求相悖。）
	local nTrack, nPlat = 0, 0
	if not active then
		nTrack = disambiguate(trackLabels, trackPaths)
		nPlat = disambiguate(platformLabels, platformPaths)
	end

	local newTracks, newPlats = {}, {}
	for i = 1, #trackPaths do
		newTracks[i] = { path = trackPaths[i], label = trackLabels[i] }
	end
	for i = 1, #platformPaths do
		newPlats[i] = { path = platformPaths[i], label = platformLabels[i], span = platformSpans[i] }
	end

	-- ★ 尽量保住当前选择（列表换血时不要让玩家"选的东西悄悄跑了"）
	local keepT = keepSelection(S.tracks, S.trackIdx, newTracks)
	local keepP = keepSelection(S.platforms, S.platformIdx, newPlats)
	S.tracks, S.platforms = newTracks, newPlats
	if keepT ~= nil then S.trackIdx = keepT end
	if keepP ~= nil then S.platformIdx = keepP end

	-- 日志只在"枚举结果变了"时打一次（这一函数在 getDefinition 与窗口首帧都会被调）。
	local key = tostring(#S.tracks) .. "/" .. tostring(#S.platforms) .. "/" .. tostring(nTrack) .. "/" .. tostring(nPlat)
		.. "/" .. tostring(active) .. "/" .. tostring(yf.year) .. "/" .. tostring(refilterWhy)
	if key ~= lastEnumKey and debugPrint then
		lastEnumKey = key
		debugPrint(string.format("[ASE] 素材枚举%s：轨道 %d 项（消歧 %d），站台 %d 项（消歧 %d）",
			refilterWhy == "year" and "（年份推进 ⇒ 重筛）"
				or (refilterWhy == "toggle" and "（开关变化 ⇒ 重筛）" or ""),
			#S.tracks, nTrack, #S.platforms, nPlat))
		-- ★ 年份筛选实况：把"开关状态 + 引擎给的原值 + 当年年份 + 滤掉几条"都打出来。
		--   实机排查"勾了没反应"时，这一行就能定位到是"参数没读到"还是"年份判定不对"。
		debugPrint(string.format(
			"[ASE] 年份筛选：%s（参数 raw=%s, source=%s, 当前年份=%s）⇒ 轨道滤掉 %d 条%s，站台滤掉 %d 条%s",
			active and "开" or "关",
			tostring(yf.raw), tostring(yf.source), tostring(yf.year),
			droppedTracks, fallbackTracks and "（筛空 ⇒ 回落未筛）" or "",
			droppedPlats, fallbackPlats and "（筛空 ⇒ 回落未筛）" or ""))
		-- 抽查前几条最终显示串 —— 日志里就能确认"下拉到底显示了什么"（不必靠截图）。
		local head = {}
		for i = 1, math.min(3, #S.tracks) do head[#head + 1] = S.tracks[i].label end
		for i = 1, math.min(3, #S.platforms) do head[#head + 1] = S.platforms[i].label end
		if #head > 0 then debugPrint("[ASE] 下拉样例: " .. table.concat(head, " | ")) end
	end

	-- 下标越界回落（资源列表可能随 DLC / 其它 mod 变化）
	if S.trackIdx < 1 or S.trackIdx > #S.tracks then S.trackIdx = 1 end
	if S.platformIdx < 1 or S.platformIdx > #S.platforms then S.platformIdx = 1 end
	return #S.tracks > 0 or #S.platforms > 0
end

-- ===== 选择 ==================================================================

--- 切换插入类型。kind 只接受 "track" / "platform"（其它值忽略，保持原值）。
function S.setKind(kind)
	if kind ~= "track" and kind ~= "platform" then return end
	if S.kind == kind then return end
	S.kind = kind
	touch()
end

function S.setTrackIndex(i)
	i = math.floor(tonumber(i) or 0)
	if i < 1 then return end
	if #S.tracks > 0 and i > #S.tracks then return end
	if S.trackIdx == i then return end
	S.trackIdx = i
	touch()
end

function S.setPlatformIndex(i)
	i = math.floor(tonumber(i) or 0)
	if i < 1 then return end
	if #S.platforms > 0 and i > #S.platforms then return end
	if S.platformIdx == i then return end
	S.platformIdx = i
	touch()
end

-- ===== 雨棚（rev 96，用户需求 2026-11-06） ====================================

--- 当前选中的站台属于哪一类（决定雨棚槽位 type）。
--   判定与 resolve() 完全同源：span ≥ 2 ⇒ 货运站台，否则客运站台。
function S.stationKind()
	if S.kind ~= "platform" then return nil end
	local item = S.platforms[S.platformIdx]
	if item == nil then return nil end
	return ((tonumber(item.span) or 1) >= 2) and "platform_cargo" or "platform_pax"
end

--- 刷新雨棚候选（幂等；窗口每帧可调）。
--   缓存键 = 「站台种类|当前年份」—— 换站台/过年份才重扫 moduleRep。
--   保持玩家已选的那款（资源还在就沿用），否则回落到 ops 给的默认下标
--   （= 原版「平台顶棚」当前年代那款，用户需求 4）。
function S.ensureRoofs(force)
	local ops = S.ops()
	local sk = S.stationKind()
	if ops == nil or ops.listRoofs == nil or sk == nil then
		S.roofs, S.roofIdx, S.roofKey = {}, 1, nil
		return S.roofs
	end

	local year = nil
	if ops.currentYear ~= nil then
		local ok, y = pcall(ops.currentYear)
		if ok then year = y end
	end
	local key = tostring(sk) .. "|" .. tostring(year)
	if not force and S.roofKey == key then return S.roofs end

	local prev = nil
	if S.roofKey ~= nil and S.roofIdx > 1 then
		local it = S.roofs[S.roofIdx - 1]
		if it ~= nil then prev = it.path end
	end

	local list = ops.listRoofs(sk, year) or {}
	S.roofs = list
	S.roofKey = key

	local idx = nil
	if prev ~= nil then
		for i, it in ipairs(list) do
			if it.path == prev then idx = i + 1; break end
		end
	end
	if idx == nil and ops.defaultRoofIndex ~= nil then
		local ok, v = pcall(ops.defaultRoofIndex, list, year, sk)
		if ok and type(v) == "number" then idx = v end
	end
	if idx == nil or idx < 1 or idx > #list + 1 then idx = 1 end
	S.roofIdx = idx
	return list
end

--- 下拉回调：1 = 无雨棚，n+1 = 第 n 个候选。
function S.setRoofIndex(i)
	i = math.floor(tonumber(i) or 0)
	if i < 1 then return end
	if i > #S.roofs + 1 then return end
	if S.roofIdx == i then return end
	S.roofIdx = i
	touch()
end

--- 配置项是否显示（用户需求 1/2）：选中「站台」且**有可用雨棚**。
--   货运站台的候选恒为空 ⇒ 自动隐藏，不需要写死"货运不给"。
function S.roofVisible()
	return (S.kind == "platform") and (#S.roofs > 0)
end

--- 当前选中的雨棚资源路径（nil = 无雨棚）。
function S.currentRoofPath()
	if S.roofIdx <= 1 then return nil end
	local it = S.roofs[S.roofIdx - 1]
	return it and it.path or nil
end

--- 下拉数据：[1] = 「无雨棚」，其后是候选。窗口直接照此渲染。
function S.roofItems()
	local out = { { path = nil, labelKey = "ase_roof_none" } }
	for _, it in ipairs(S.roofs) do out[#out + 1] = it end
	return out
end

--- 切换长度建造模式。只接受 1 / 2（其它值忽略，保持原值）。
--   与 setKind 同款守卫：窗口按钮只发合法值，这里再拦一层。
function S.setLengthMode(m)
	m = math.floor(tonumber(m) or 0)
	if m ~= 1 and m ~= 2 then return end
	if S.lengthMode == m then return end
	S.lengthMode = m
	touch()
end

--- ★ rev 86：设置宽度上限修改工具的目标宽度（滑动条回调）。
--   越界/非数一律吸附到最近合法档位（绝不留下非法值 —— 它会直接写进车站参数）。
function S.setWidenWidth(w)
	local v = S.clampWidenWidth(w)
	if S.widenWidth == v then return end
	S.widenWidth = v
	touch()
end

-- ★ rev 74（2026-10-13 用户澄清）：恢复 rev 71 的"解释文字随工具变前缀"设计。
--   用户原话：**"插入和替换的字样本来就要随工具不同而改变"** —— rev 73 撤错了。
--   rev 72 用户真正不满的只是**文案内容**被改坏：模式二在 rev 72 被错改成
--   「…跟随选中的列」，用户要的是「…跟随选中的轨道或站台」（strings.json 已改回）。
--   键规则（与 rev 71 一致）：模式 × 当前工具 → ase_len_desc{1,2}[_insert|_replace]。
function S.lengthModeExplainKey(tool)
	local n = tonumber(S.lengthMode) or 1
	local suffix
	if tool == "insert" then
		suffix = "_insert"
	elseif tool == "replace" then
		suffix = "_replace"
	else
		suffix = ""
	end
	return "ase_len_desc" .. tostring(n) .. suffix
end

-- ===== 文本宽度估算 / 折行（**纯函数**，有离线单测） =========================
--
-- 为什么需要：参数窗口的宽度是**写死的**（`CTRL = 244`），而文案是**三语**的。
--   rev 80 用户实测：英文档 `Follow selection` / `Insert length follows the
--   station's maximum length` 都会**溢出**（按钮文字出框、说明文字被截断），
--   中文档却正好 —— 因为拉丁字母与汉字的宽度差一倍以上。
--   ⇒ 窗口渲染时按"估算宽度"自适应：按钮太挤就降一档字号、
--     说明文字太长就折成两行。判据做成纯函数 ⇒ 能在 fengari 里单测。
--
-- 宽度单位是 **em**（1 em = 当前字号的 1 个汉字宽）。em × 字号像素 = 像素宽。
--   依据 `gui/main/font_scaling.css.lua:88-99`：`font-scale-body` 在
--   small / medium / large 三档分别是 14 / 17 / 19 px。
--   字母宽度按 Roboto/RobotoCondensed 一类无衬线字体的常见 advance 分档近似，
--   宁可**估宽**（早一点折行 / 早一点降字号）也不要估窄。
local EM_DEFAULT = 0.70       -- 其它 ASCII
local EM_SPACE = 0.28
local EM_NARROW = 0.28        -- i l j t . , ' : ; ( ) [ ] ! |
local EM_DIGIT_UPPER = 0.62   -- 0-9 A-Z（M / W 另算）
local EM_WIDE = 0.90          -- M W
local EM_LOWER = 0.55         -- 其它小写字母
local EM_CJK = 1.00           -- 汉字 / 全角标点

--- 单个字符的宽度（em）。`b` = 该字符的**首字节**（UTF-8）。
local function charEm(b)
	if b >= 0xE0 then return EM_CJK end          -- 3 字节（汉字、全角符号…）
	if b >= 0x80 then return 0.60 end            -- 2 字节（拉丁扩展、重音字母…）
	local c = string.char(b)
	if c == " " then return EM_SPACE end
	if string.find("iljt.,':;()[]!|", c, 1, true) then return EM_NARROW end
	if c == "M" or c == "W" then return EM_WIDE end
	if (b >= 0x30 and b <= 0x39) or (b >= 0x41 and b <= 0x5A) then return EM_DIGIT_UPPER end
	if b >= 0x61 and b <= 0x7A then return EM_LOWER end
	return EM_DEFAULT
end

--- 纯函数：估算一串文本的显示宽度（em）。UTF-8 按字节手工解码（不依赖 utf8 库）。
function S.textWidthEm(s)
	if type(s) ~= "string" then return 0 end
	local total, i, n = 0, 1, #s
	while i <= n do
		local b = string.byte(s, i)
		total = total + charEm(b)
		if b >= 0xF0 then i = i + 4
		elseif b >= 0xE0 then i = i + 3
		elseif b >= 0xC2 then i = i + 2
		else i = i + 1 end
	end
	return total
end

--- 纯函数：按可用宽度 `maxEm` 把文本折成**最多 maxLines 行**。
--   · 优先在**空格**处断行（拉丁文）；中文没有空格 ⇒ 按宽度硬断（正常做法）。
--   · **绝不丢字**：行数用尽时，剩下的全部并进最后一行（宁可溢出也不吞文案）。
--   返回 { "第一行", "第二行", ... }，至少一行。
function S.wrapTextEm(s, maxEm, maxLines)
	s = tostring(s or "")
	maxLines = math.max(1, math.floor(tonumber(maxLines) or 1))
	maxEm = tonumber(maxEm) or 0
	if maxEm <= 0 then return { s } end

	local lines = {}
	local i, n = 1, #s
	-- 预留行数给"后面还要断"的情况：最后一行不再断，直接吃完
	while i <= n and #lines < maxLines do
		local last = (#lines == maxLines - 1)
		local width, j = 0, i
		local lastSpace = nil      -- 行内最后一个可断点（空格字符的起点）
		while j <= n do
			local b = string.byte(s, j)
			local w = charEm(b)
			local adv = (b >= 0xF0) and 4 or (b >= 0xE0) and 3 or (b >= 0xC2) and 2 or 1
			if (not last) and width + w > maxEm then break end
			width = width + w
			if b == 0x20 then lastSpace = j end
			j = j + adv
		end
		if last or j > n then
			-- 最后一行 / 已经吃完：整段收下（去掉行首行尾空格）
			local chunk = string.sub(s, i)
			chunk = string.gsub(chunk, "^%s+", "")
			lines[#lines + 1] = chunk
			i = n + 1
		elseif lastSpace ~= nil and lastSpace > i then
			-- 在断点处断，断点那个空格丢掉
			lines[#lines + 1] = string.sub(s, i, lastSpace - 1)
			i = lastSpace + 1
		else
			-- 没有断点（中文/超长单词）：硬断
			--   ⚠️ 若单个字符本身就超宽（j 没前进），强制吃一个字符 ——
			--      否则 i 不动会死循环。
			if j <= i then
				local b = string.byte(s, i)
				j = i + ((b >= 0xF0) and 4 or (b >= 0xE0) and 3 or (b >= 0xC2) and 2 or 1)
			end
			lines[#lines + 1] = string.sub(s, i, j - 1)
			i = j
		end
		-- 吃掉下一行开头的空格
		while i <= n and string.byte(s, i) == 0x20 do i = i + 1 end
	end
	-- 空串也要**至少返回一行**（调用方直接取 lines[1] 渲染，不能是 nil）
	if #lines == 0 then lines[1] = "" end
	return lines
end

-- ===== 翻译成工具动作要的 opt（**纯函数**，有离线单测） ======================

--- 把当前选择翻译成 `bg_ops.plan(con, mode, opt)` 需要的 opt。
--   ★ 纯函数：只读 S.kind / S.trackIdx / S.platformIdx / S.tracks / S.platforms，
--     不碰 api.*。因此可以在 fengari 里直接单测（见 tests/test_state.lua）。
--   · 列表为空 / 下标越界 ⇒ asset = nil（工具侧会给出"没有可选资源"的提示，
--     而不是把 nil 塞进引擎）。
--   · 插入方向**固定向右**（参数面板里的「插入位置」已删除，2026-10-08 用户决定）：
--     新列插在"选中列（含跨格）之后"，正好等于列高亮图标所示的位置。
--     替换是原地换掉选中列（内核忽略 side）。
--   · maxI / minI 已删除（宽度预检参数取消）⇒ 恒为 nil，交给引擎判定，
--     从而适配任意上限的车站。
function S.resolve()
	local opt = {
		side = "right",
		maxI = nil,
		minI = nil,
		kind = S.kind,
		asset = nil,
		-- 长度建造模式（rev 71）：1 = 车站最大长度（内核缺省，nil 也行）；
		-- 2 = 跟随选中的轨道或站台。这里显式透传，内核按 spec.followSelected 解释。
		lengthMode = (tonumber(S.lengthMode) == 2) and 2 or 1,
		-- ★ rev 86（宽度上限修改工具）：目标宽度（格）。内核不管它，由 bg_ops 的
		--   `plan` 分支翻译成车站资源的 `forwardDist`。
		widenWidth = S.widenWidth,
	}

	if S.kind == "platform" then
		local item = S.platforms[S.platformIdx]
		local span = (item and item.span) or 1
		opt.kind = (span >= 2) and "platform_cargo" or "platform_pax"
		opt.asset = item and item.path or nil
		-- ★ rev 96（用户需求）：雨棚由窗口下拉决定（下标 1 = 无雨棚 ⇒ nil）。
		--   `roofSet = true` 告诉 bg_ops「这是玩家明确选的」—— 选了「无雨棚」就是真的不加，
		--   不要再用"沿用车站已有雨棚"去兜底（否则玩家会发现选项被忽略）。
		--   ⚠️ 这里**不**调 ensureRoofs：resolve 是纯函数（单测在 fengari 里跑，不能碰 api）。
		--     候选由窗口渲染与工具每帧入口负责刷新（见 bg_state.ensureRoofs 的注释）。
		opt.roof = S.currentRoofPath()
		opt.roofSet = true
		opt.addon = nil
	else
		local item = S.tracks[S.trackIdx]
		opt.asset = item and item.path or nil
	end
	return opt
end

--- 诊断用：本次 mod 装载的 ops 是否可用（false ⇒ 工具会给出"内核未载入"提示）。
function S.hasOps()
	return ops ~= nil
end

S.ops = function() return ops end

return S
