--[[----------------------------------------------------------------------------
bg_math.lua —— 4x4 仿射矩阵求逆 + 世界坐标 → 车站网格坐标（纯 Lua，可离线单测）

为什么需要它：
  自定义工具（construction_tool）的 onHover/onSelect 只拿到"鼠标下的实体"，
  拿不到"指向车站的哪一列"。所以用鼠标的世界坐标，反变换到车站局部空间：
      局部 = inv(车站变换) * 世界坐标
      i = 局部X / 5      （platformWidth = 5 m，横向格）
      j = 局部Y / 40     （platformLength = 40 m，纵向格）
  这两个换算与原版 addSlot 里的
      transf.rotZYXTransl(0, vec3.new(i * platformWidth + offset, j * platformLength, 0))
  完全对应。

矩阵约定（与原版 mat4.tl 一致，行主序、平移在最后一行）：
  { m11,m12,m13,0,  m21,m22,m23,0,  m31,m32,m33,0,  tx,ty,tz,1 }
  point' = point * M   （行向量右乘）
------------------------------------------------------------------------------]]

local M = {}

M.PLATFORM_WIDTH  = 5
M.PLATFORM_LENGTH = 40

local function idx(m, r, c) return m[(r - 1) * 4 + c] end

--- 4x4 仿射矩阵求逆（只处理旋转+平移+缩放，足够覆盖车站变换）
-- @return 逆矩阵（16 值表）或 nil（奇异）
function M.invert(m)
	if type(m) ~= "table" or #m < 16 then return nil end

	-- 取左上 3x3
	local a11, a12, a13 = idx(m, 1, 1), idx(m, 1, 2), idx(m, 1, 3)
	local a21, a22, a23 = idx(m, 2, 1), idx(m, 2, 2), idx(m, 2, 3)
	local a31, a32, a33 = idx(m, 3, 1), idx(m, 3, 2), idx(m, 3, 3)
	-- 平移（最后一行前三列）
	local tx, ty, tz = idx(m, 4, 1), idx(m, 4, 2), idx(m, 4, 3)

	local det = a11 * (a22 * a33 - a23 * a32)
	         - a12 * (a21 * a33 - a23 * a31)
	         + a13 * (a21 * a32 - a22 * a31)
	if math.abs(det) < 1e-12 then return nil end
	local id = 1 / det

	-- 3x3 的逆（伴随矩阵转置）
	local b11 = (a22 * a33 - a23 * a32) * id
	local b12 = (a13 * a32 - a12 * a33) * id
	local b13 = (a12 * a23 - a13 * a22) * id
	local b21 = (a23 * a31 - a21 * a33) * id
	local b22 = (a11 * a33 - a13 * a31) * id
	local b23 = (a13 * a21 - a11 * a23) * id
	local b31 = (a21 * a32 - a22 * a31) * id
	local b32 = (a12 * a31 - a11 * a32) * id
	local b33 = (a11 * a22 - a12 * a21) * id

	-- 新平移 = -T * B（行向量约定）
	local ntx = -(tx * b11 + ty * b21 + tz * b31)
	local nty = -(tx * b12 + ty * b22 + tz * b32)
	local ntz = -(tx * b13 + ty * b23 + tz * b33)

	return {
		b11, b12, b13, 0,
		b21, b22, b23, 0,
		b31, b32, b33, 0,
		ntx, nty, ntz, 1,
	}
end

--- 行向量右乘：p' = p * m（p = {x,y,z,1}）
function M.transformPoint(m, x, y, z)
	if type(m) ~= "table" or #m < 16 then return x, y, z end
	local nx = x * idx(m, 1, 1) + y * idx(m, 2, 1) + z * idx(m, 3, 1) + idx(m, 4, 1)
	local ny = x * idx(m, 1, 2) + y * idx(m, 2, 2) + z * idx(m, 3, 2) + idx(m, 4, 2)
	local nz = x * idx(m, 1, 3) + y * idx(m, 2, 3) + z * idx(m, 3, 3) + idx(m, 4, 3)
	return nx, ny, nz
end

--- 世界坐标 → 车站网格坐标
-- @param stationTransf 车站 construction 的 transf（16 值）
-- @param wx,wy,wz      鼠标的世界坐标（api.gui.mouse.getTerrainPosition()）
-- @return i, j, localX, localY   或 nil
function M.worldToCell(stationTransf, wx, wy, wz)
	local inv = M.invert(stationTransf)
	if inv == nil then return nil end
	local lx, ly = M.transformPoint(inv, wx, wy, wz or 0)
	local i = math.floor(lx / M.PLATFORM_WIDTH + 0.5)
	local j = math.floor(ly / M.PLATFORM_LENGTH + 0.5)
	return i, j, lx, ly
end

-- ===== 引擎 Mat4f 的直接读取（列主序 / 列向量约定） =========================
--
-- ⚠️ 教训：**不要用 `api.type.Mat4f`** —— 那个记录并不暴露在 `api.type` 下（实测为 nil），
--   也没有 `inverse`。但引擎 Mat4f 支持 `m[i]` 下标（16 个元素），读出来自己算即可。
--
-- 约定取证（原版 `base/content/scripts.zip!scripts/mat4.tl`，逐字核对）：
--     mat4_util.getTransl = function(m) return vec3.new(m[13], m[14], m[15]) end
--     mat4_util.print: 第一行打出 m[1], m[5], m[9], m[13]
--     mat4_util.new(col1, col2, col3, col4)   -- 按**列**构造
--   ⇒ 存储是**列主序**：R 的第 c 列 = (m[(c-1)*4+1], m[(c-1)*4+2], m[(c-1)*4+3])
--     平移在**第 4 列** = m[13], m[14], m[15]
--   ⇒ 变换是**列向量**约定：world = R * local + t

--- 取引擎 Mat4f 的平移分量（= 该矩阵的原点在其父空间里的位置）
-- @return x, y, z   或 nil
function M.mat4Translation(M4)
	if M4 == nil then return nil end
	local x, y, z
	local ok = pcall(function() x, y, z = M4[13], M4[14], M4[15] end)
	if not ok then return nil end
	return x, y, z
end

--- 把世界坐标 (wx, wy) 投影到矩阵的**局部 x 轴**上，返回局部 x 坐标（米）。
--  用途：判断"光标落在第几格" —— 格子 i 的局部范围是 [i*W, (i+1)*W)。
--
--  ★ 为什么不能用"离哪个槽位最近"（2026-10-08 实测教训）：
--    原版 addSlot 把槽位放在格子的**左边缘**（local x = i*W），
--    光标落在格子**右半边**时它离**右侧**槽位更近 ⇒ "最近槽位法"会把列号报大 1，
--    表现出来就是"高亮图标跑到右边那一列去了"。
--  实现：沿局部 x 轴的两个世界点（原点 与 原点+1）求位移向量并归一化后做点积。
-- @return 局部 x（米）或 nil
function M.projectLocalX(M4, wx, wy)
	if M4 == nil or wx == nil or wy == nil then return nil end
	local ox, oy = M.mat4LocalToWorld(M4, 0, 0, 0)
	local ax, ay = M.mat4LocalToWorld(M4, 1, 0, 0)
	if ox == nil or ax == nil then return nil end
	local ex, ey = ax - ox, ay - oy
	local len2 = ex * ex + ey * ey
	if len2 <= 1e-9 then return nil end
	return ((wx - ox) * ex + (wy - oy) * ey) / len2
end

--- 用引擎 Mat4f 把**局部点**变换到世界坐标：world = R * local + t（列主序 + 列向量）
-- @return x, y, z   或 nil
function M.mat4LocalToWorld(M4, lx, ly, lz)
	if M4 == nil or lx == nil then return nil end
	lz = lz or 0
	local r11, r21, r31, r12, r22, r32, r13, r23, r33, tx, ty, tz
	local ok = pcall(function()
		r11, r21, r31 = M4[1], M4[2], M4[3]      -- R 的第 1 列
		r12, r22, r32 = M4[5], M4[6], M4[7]      -- R 的第 2 列
		r13, r23, r33 = M4[9], M4[10], M4[11]    -- R 的第 3 列
		tx, ty, tz = M4[13], M4[14], M4[15]
	end)
	if not ok or r11 == nil then return nil end
	local x = r11 * lx + r12 * ly + r13 * lz + tx
	local y = r21 * lx + r22 * ly + r23 * lz + ty
	local z = r31 * lx + r32 * ly + r33 * lz + tz
	return x, y, z
end

M.VERSION = "0.2.0"
return M
