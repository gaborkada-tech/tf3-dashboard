--[[----------------------------------------------------------------------------
modular_station.script.lua —— 「内置宽版车站」（advanced_station_editor 内部资源）

★ 本文件由 `tools/gen_wide_station.py` 从**原版车站脚本**自动生成，请勿手改；
  要改请改生成脚本（或改补丁段）再重新生成。

★ 文件位置是**故意**与 base 相同的相对路径
  （`content/stations/rail/modular_station/modular_station.script.lua`，
   引用为 `advanced_station_editor::/stations/rail/modular_station/modular_station.script`）：
  「Cargo & Passenger Station Range」(gabri_cargo_catchment_1) 按硬编码脚本路径白名单
  判定车站归属，剥掉 modId 前缀后必须等于 `/stations/rail/modular_station/modular_station.script`。
  换个目录段（早先的 `_wide/`）就会让它的面板 / 建造滑块 / 半径缩放对本站全部失效。
  命名空间不同 ⇒ 与原版车站互不影响。

与原版（`base/content/stations/rail.zip!rail/modular_station/modular_station.script.lua`）
的差异只有四处，其余逐字相同：
  ① 所有 base 资源路径补 `::` 前缀（静态）+ 运行期 `qualifyBaseResources(result)` 兜底；
  ② `updateFn` 内的 `local forwardDist = 15` 改为读车站参数 `params.aseForwardDist`；
  ③ `updateFn` 开头按 `params.aseJMin/aseJMax` 写回长度边界（rev 100；没有该参数时不做事）；
  ④ 本注释块。
长度机制、站房规则、连接器、边列表、成本……其余全部一字未动
⇒ 满足用户需求「在已有模块不变的情况下」换资源 + 「车站最大长度不做修改」。

`forwardDist` 由 ASE 的「宽度上限修改工具」在换资源时写入（宽度 - 10）；
缺省 15 = 原版上限 25 格。
------------------------------------------------------------------------------]]

local vec2 = require "::/scripts/vec2.tl"
local vec3 = require "::/scripts/vec3.tl"
local transf = require "::/scripts/mat4.tl"
local constructionutil = require "::/scripts/construction/constructionutil.lua"
local collider_util_serialized = require "::/scripts/construction/collider_util_serialized.tl"
local modulesutil = require "::/scripts/construction/modulesutil.lua"
local trainstationutil = require "::/stations/rail/trainstationutil.lua"
local laneutil = require "::/scripts/construction/laneutil.lua"
local table_util = ug_require "::/scripts/table_util.tl"

-- ===== [ASE] 运行时 base 路径修正 ================================================
-- 原版脚本是在 base 命名空间里跑的，里面产出的资源路径是单斜杠形式（"/stations/..."）。
-- 本脚本住在 mod 命名空间里 ⇒ 单斜杠路径会被解析到本 mod 而找不到资源
-- （表现 = 模型 / 模块整片消失）。引擎校验模型存在性的时机在
-- terminateConstructionHook 之后，所以在钩子末尾把整棵 result 补上 "::" 前缀即可。
-- 做法照抄用户自己的宽版车站 mod（bigger_stations，社区做法同源 accad_nexus）；
-- 对已经是 "::/..." 的字符串幂等。
local function qualifyBaseResources(value, seen)
	if type(value) == "string" then
		if value:match("^/stations/") or value:match("^/assets/") or value:match("^/terrain/")
			or value:match("^/infrastructure/") or value:match("^/trainstation___/") then
			return "::" .. value
		end
		return value
	end
	if type(value) ~= "table" then return value end
	seen = seen or {}
	if seen[value] then return value end
	seen[value] = true
	for k, v in pairs(value) do value[k] = qualifyBaseResources(v, seen) end
	return value
end
-- ===============================================================================

--Begin Generated
local generatedData = {
	["conn"] = {
		curves = {
			["perron_5_head_con"] = {
				{ { -2.50000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, { -0.00000, -2.50000, 1.10000 }, { -0.00000, -2.50000, 1.10000 }, },
				{ { -2.50000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, { -0.00000, 2.50000, 1.10000 }, { -0.00000, 2.50000, 1.10000 }, },
				{ { -2.50000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, { -0.00000, 0.00000, 1.10000 }, { -0.00000, 0.00000, 1.10000 }, },
				{ { -2.50000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, { -2.50000, 2.50000, 1.10000 }, { -2.50000, 2.50000, 1.10000 }, },
				{ { -5.00000, 0.00000, 1.10000 }, { -5.00000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, },
				{ { -2.50000, -2.50000, 1.10000 }, { -2.50000, -2.50000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, },
			},
			["perron_5_head"] = {
				{ { -2.50000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, { -0.00000, -2.50000, 1.10000 }, { -0.00000, -2.50000, 1.10000 }, },
				{ { -2.50000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, { -0.00000, 2.50000, 1.10000 }, { -0.00000, 2.50000, 1.10000 }, },
				{ { -2.50000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, { -0.00000, 0.00000, 1.10000 }, { -0.00000, 0.00000, 1.10000 }, },
				{ { -2.50000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, { -2.50000, 2.50000, 1.10000 }, { -2.50000, 2.50000, 1.10000 }, },
				{ { -5.00000, 0.00000, 1.10000 }, { -5.00000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, },
				{ { -2.50000, -2.50000, 1.10000 }, { -2.50000, -2.50000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, { -2.50000, 0.00000, 1.10000 }, },
			},
		},
	},
}
--End Generated

		
function data()

local mainBuildingSlotId = 3400000
local platformSlotId = 4400000
local cargoPlatformSlotId =  6400000
local passengerPlatformSlotId = 7400000
local trackSlotId = 8400000
local stairsSlotId = 9400000
local passengerPlatformRoofSlotId = 10400000
local passengerPlatformAddonSlotId = 10800000

local platformLength = 40
local platformWidth = 5

local mainBuildingPosition = vec3.new(-10, 0, 0)

local jMin = trainstationutil.stationYMin
local jMax = trainstationutil.stationYMax

local mainBuildingTag = 0
local trackTag = 1
local platformTag = 2
local addonTag = 3

local headLeftTag = 0
local headRightTag = 1
local throughFrontTag = 2
local throughBackTag = 3

local cargoTag = 0
local passengerTag = 1

local genericAddonTag = 0
local roofTag = 1

local function GetId(type, subtype, i, j, k, o)
	if o == nil then o = 0 end
	if type == mainBuildingTag then
		local offset = 0
		if subtype == headLeftTag then 
			offset = 300000
			return mainBuildingSlotId + offset + 1000 * i + 20 * j + o
		elseif subtype == headRightTag then 
			offset = 400000
			return mainBuildingSlotId + offset + 1000 * i + 20 * j + o
		elseif subtype == throughFrontTag then 
			offset = 200000 
			return mainBuildingSlotId + offset + 3000 * i + 40 * j + 10 * k + o
		elseif subtype == throughBackTag then 
			offset = 0
			return mainBuildingSlotId + offset + 3000 * i + 40 * j + 10 * k + o
		end
	elseif type == trackTag then
		return trackSlotId + 1000 * i + 10 * j
	elseif type == platformTag then
		return (subtype == cargoTag and cargoPlatformSlotId or passengerPlatformSlotId) + 1000 * i + 10 * j
	elseif type == addonTag then
		return ((subtype == genericAddonTag) and passengerPlatformAddonSlotId or passengerPlatformRoofSlotId) + 1000 * i + 10 * j
	end
end

local eraAStart = 1900
local eraBStart = 1950
local eraCStart = 1990

local function getEra(year) 
	return year >= eraCStart and "c" or year >= eraBStart and "b" or "a"
end

return { 
	createTemplateFn = function(captureParams, params)
		local result = {}

		if not params.trackType then params.trackType = 1 end
		if not params.catenary then params.catenary = 1 end

		--local cargo = params.type == 1
		--local head = params.head == 1
		local cargo = params.templateIndex >= 6
		local head = params.templateIndex % 2 == 1
		local year = params.year
		local era = getEra(year)
		local specialization = ""
		local variant = cargo and "cargo" or "era_" .. era
		
		local lmap = { 0, 1, 2, 3, 5, 7, 9 }
		params.length = lmap[params.length + 1]
		
		local s = params.length and -math.floor(params.length / 2) or 0
		local e = params.length and math.ceil(params.length / 2) or 0
		local even = (e - s) % 2 == 0
		
		local offset = 1
		local mbModule = "::/stations/rail/modular_station/main_building_3_" .. variant .. ".module"
		local level = 3
		if params.tracks < 3 then
			offset = 0
			mbModule = "::/stations/rail/modular_station/main_building_1_" .. variant .. ".module"
			level = 1
		elseif params.tracks < 6 then
			offset = 0
			mbModule = "::/stations/rail/modular_station/main_building_2_" .. variant .. ".module"
			level = 2
		end

		if params.specialization == 2 then
			specialization = "_liquid"
		elseif params.specialization == 3 then
			specialization = "_bulk"
		elseif params.specialization == 4 then
			specialization = "_flatbed"
		elseif params.specialization == 5 then
			specialization = "_goods"
		end

		local function AddTrack(i, s, e)
			for j = s,e do
				local id = GetId(trackTag, nil, i, j)
				if params.catenary == 1 and params.trackType == 1 then result[id] = "::/trainstation___/infrastructure/track/simple/simple.street_template"
				elseif params.catenary == 1 and params.trackType == 2 then result[id] = "::/trainstation___/infrastructure/track/standard/standard.street_template"
				elseif params.catenary == 1 and params.trackType == 3 then result[id] = "::/trainstation___/infrastructure/track/high_speed/high_speed.street_template"
				elseif params.catenary == 2 and params.trackType == 1 then result[id] = "::/trainstation___/infrastructure/track/simple/simple_catenary.street_template"
				elseif params.catenary == 2 and params.trackType == 2 then result[id] = "::/trainstation___/infrastructure/track/standard/standard_catenary.street_template"
				elseif params.catenary == 2 and params.trackType == 3 then result[id] = "::/trainstation___/infrastructure/track/high_speed/high_speed_catenary.street_template"
				end
			end
		end
		local function AddCargo(i, s, e)
			for j = s,e do result[GetId(platformTag, cargoTag, i, j)] = "::/stations/rail/modular_station/platform_cargo_era_" .. era .. specialization .. ".module" end
		end
		local function AddPassenger(i, s, e)
			local center = math.floor((e - s) / 2) + s
			local dist = e - s
			local roofModule = "::/stations/rail/modular_station/platform_passenger_roof_era_" .. era .. ".module"
			local curvedRoofModule = (level == 3 and era == "c") 
				and "::/stations/rail/modular_station/platform_passenger_roof_curved_era_" .. era .. ".module" 
				or roofModule
			local underpassModule = "::/stations/rail/modular_station/addon_platform_passenger_stairs_era_" .. era .. ".module" 
			local platformModule = "::/stations/rail/modular_station/platform_passenger_era_" .. era .. ".module" 

			for j = s, e do  
				if not head then
					local id = GetId(platformTag, passengerTag, i, j)
					result[id] = platformModule
					if (j == center or (dist > 3 and j == s + 1) or (dist > 3 and j == e - 1) ) then
						result[GetId(addonTag, genericAddonTag, i, j)] =  underpassModule
					end
					if (j ~= s and j ~= e) or e - s <= 3 then
						result[GetId(addonTag, roofTag, i, j)] = (not even and (j == center or j == center + 1) or j == center)
							and curvedRoofModule or roofModule 
					end
				else
					local id = GetId(platformTag, passengerTag, i, j)
					result[id] = platformModule
					if (j == center or j == s or (dist > 3 and j == e - 1) ) then
						result[GetId(addonTag, genericAddonTag, i, j)] = underpassModule
					end
					if j ~= e or j == s or j == s + 1 then
						result[GetId(addonTag, roofTag, i, j)] = j == s and curvedRoofModule or roofModule 
					end
				end
			end
		end
		
		local function GetSideModuleAndOffset(variant, level)
			local offset = level - 2
			if level == 1 then offset = 5 end
			if level == 3 and not  (variant == "era_a" or variant == "era_c" or variant == "era_b") then offset = 0 end

			return "::/stations/rail/modular_station/side_building_" .. level .. "_" .. variant .. ".module", offset
		end
		
		if head then
			local mul = cargo and 2 or 1
			local c = params.tracks and (math.floor((params.tracks+1) / 2) + 1) * mul + 1 + params.tracks or 1
			c = math.floor(c / 2) - 1
			local l = -math.floor(params.length / 2)
			result[GetId(mainBuildingTag, headLeftTag, c, l, nil, offset)] = mbModule
		else
			local k = 0
			if not even then k = 2 end
			result[mainBuildingSlotId          + 10 * k + offset] = mbModule
			if level >= 3 then
				local i = (variant == "era_a" or variant == "era_c" or variant == "era_b") and 2 or 0
				if params.length > 5 then
					local m, o = GetSideModuleAndOffset(variant, level - 2)
					result[GetId(mainBuildingTag, throughBackTag, 0, 2, k+0+i, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -2, k-1-i, o)] = m
					local m, o = GetSideModuleAndOffset(variant, level - 1)
					result[GetId(mainBuildingTag, throughBackTag, 0, 2, k-1+i, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -2, k+1-i, o)] = m
					local m, o = GetSideModuleAndOffset(variant, level - 1)
					result[GetId(mainBuildingTag, throughBackTag, 0, 1, k+1+i, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -1, k-1-i, o)] = m
					local m, o = GetSideModuleAndOffset(variant, level)
					result[GetId(mainBuildingTag, throughBackTag, 0, 1, k-1+i/2, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -1, k+1-i/2, o)] = m
				elseif params.length > 4 then
					local m, o = GetSideModuleAndOffset(variant, level - 2)
					result[GetId(mainBuildingTag, throughBackTag, 0, 2, k-2+i, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -2, k+1-i, o)] = m
					local m, o = GetSideModuleAndOffset(variant, level - 1)
					result[GetId(mainBuildingTag, throughBackTag, 0, 1, k+1+i, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -1, k-1-i, o)] = m
					local m, o = GetSideModuleAndOffset(variant, level)
					result[GetId(mainBuildingTag, throughBackTag, 0, 1, k-1+i/2, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -1, k+1-i/2, o)] = m
				elseif params.length > 3 then
					local m, o = GetSideModuleAndOffset(variant, level - 2)
					result[GetId(mainBuildingTag, throughBackTag, 0, 1, k, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -1, k-1, o)] = m
					local m, o = GetSideModuleAndOffset(variant, level - 1)
					result[GetId(mainBuildingTag, throughBackTag, 0, 1, k-1, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -1, k+1, o)] = m
				elseif params.length > 1 then
					local m, o = GetSideModuleAndOffset(variant, level - 1)
					result[GetId(mainBuildingTag, throughBackTag, 0, 1, k-1, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -1, k+1, o)] = m
				end
			elseif level >= 2 then
				if params.length > 4 then
					local m, o = GetSideModuleAndOffset(variant, 2)
					result[GetId(mainBuildingTag, throughBackTag, 0, 0, k+2, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -1, k+2, o)] = m
					local m, o = GetSideModuleAndOffset(variant, 1)
					result[GetId(mainBuildingTag, throughBackTag, 0, 1, k-1, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -1, k+0, o)] = m
				elseif params.length > 2 then
					local m, o = GetSideModuleAndOffset(variant, 1)
					result[GetId(mainBuildingTag, throughBackTag, 0, 0, k+1, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, 0, k-2, o)] = m
				end
			else
				if params.length > 2 then
				local m, o = GetSideModuleAndOffset(variant, 1)
					result[GetId(mainBuildingTag, throughBackTag, 0, 0, k+1, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, 0, k-2, o)] = m
				end
				if params.length > 4 then
				local m, o = GetSideModuleAndOffset(variant, 1)
					result[GetId(mainBuildingTag, throughBackTag, 0, 0, k+2, o)] = m
					result[GetId(mainBuildingTag, throughBackTag, 0, -1, k+1, o)] = m
				end
			end
		end
	
		if not cargo then
			AddPassenger(0, s, e)
			AddTrack(1, s, e)
			if params.tracks >= 2 then 
				AddTrack(2, s, e)
				AddPassenger(3, s, e)
			end
			if params.tracks >= 3 then 
				AddTrack(4, s, e)
			end
			if params.tracks >= 4 then 
				AddTrack(5, s, e)
				AddPassenger(6, s, e)
			end
			if params.tracks >= 5 then 
				AddTrack(7, s, e)
			end
			if params.tracks >= 6 then 
				AddTrack(8, s, e)
				AddPassenger(9, s, e)
			end
			if params.tracks >= 7 then 
				AddTrack(10, s, e)
			end
			if params.tracks >= 8 then 
				AddTrack(11, s, e)
				AddPassenger(12, s, e)
			end
		end
		if cargo then
			AddCargo(0, s, e)
			AddTrack(2, s, e)
			if params.tracks >= 2 then 
				AddTrack(3, s, e)
				AddCargo(4, s, e)
			end
			if params.tracks >= 3 then 
				AddTrack(6, s, e)
			end
			if params.tracks >= 4 then 
				AddTrack(7, s, e)
				AddCargo(8, s, e)
			end
			if params.tracks >= 5 then 
				AddTrack(10, s, e)
			end
			if params.tracks >= 6 then 
				AddTrack(11, s, e)
				AddCargo(12, s, e)
			end
			if params.tracks >= 7 then 
				AddTrack(14, s, e)
			end
			if params.tracks >= 8 then 
				AddTrack(15, s, e)
				AddCargo(16, s, e)
			end
		end
		return result
	end,
	isAffectedByToolFn = function(captureParams, params, conConfigAdd, conConfigRemove)
		if conConfigAdd.streetTemplate then
			local streetTemplate = api.res.streetTemplateRep.get(api.res.streetTemplateRep.find(conConfigAdd.streetTemplate))
			return streetTemplate.roadType == 0 -- 0: "TRACK"
		end
		return true
	end,
	params = { },
	upgradeFn = function(captureParams, params, slotId, constructionConfig)
		if params.modules[slotId] == nil then 
			return params
		end

		local paramsCopy = table_util.copy(params)

		local ResNameToModuleName = function(resName)
			local moduleName = resName:gsub("::", "__")
			moduleName = "::/trainstation_" .. tostring(moduleName)
			return moduleName
		end
		
		local SwapModule = function(slotId, to)
			if params.modules[slotId] and params.modules[slotId].name ~= to then
				paramsCopy.modules[slotId].name = to
				return true
			end
			return false
		end
		local SwapRow = function(slotId, to)
			local slotId2 = slotId
			while SwapModule(slotId2, to) do 
				slotId2 = slotId2 + 10
			end
			slotId2 = slotId
			while SwapModule(slotId2, to) do 
				slotId2 = slotId2 - 10
			end
		end

		local SwapModuleCatenaryAdd = function(slotId)
			if params.modules[slotId] ~= nil then 
				local moduleDesc = api.res.moduleRep.get(api.res.moduleRep.find(params.modules[slotId].name))
				local metadata = moduleDesc and moduleDesc.metadata or nil
				local catenaryAdd = metadata and metadata.catenaryAdd or nil
				if catenaryAdd then
					paramsCopy.modules[slotId].name = catenaryAdd
					return true
				end
			end
			return false
		end
		local SwapModuleCatenaryRemove = function(slotId)
			if params.modules[slotId] ~= nil then 
				local moduleDesc = api.res.moduleRep.get(api.res.moduleRep.find(params.modules[slotId].name))
				local metadata = moduleDesc and moduleDesc.metadata or nil
				local catenaryRemove = metadata and metadata.catenaryRemove or nil
				if catenaryRemove then
					paramsCopy.modules[slotId].name = catenaryRemove
					return true
				end
			end
			return false
		end
		local SwapRowCatenary = function(slotId, swapFn)
			local slotId2 = slotId
			while swapFn(slotId2) do 
				slotId2 = slotId2 + 10
			end
			slotId2 = slotId
			while swapFn(slotId2) do 
				slotId2 = slotId2 - 10
			end
		end

		if constructionConfig.streetTemplate then
			SwapRow(slotId, ResNameToModuleName(constructionConfig.streetTemplate))
		elseif constructionConfig.catenary then
			if constructionConfig.catenary == 2 then
				SwapRowCatenary(slotId, SwapModuleCatenaryAdd)
			else
				SwapRowCatenary(slotId, SwapModuleCatenaryRemove)
			end
		end
	
		return paramsCopy
	end,
	updateFn = function(captureParams, params)
		-- [ASE] 长度边界（rev 100）：换资源时「宽度上限修改工具」把当时的共享值
		--   `trainstationutil.stationYMin/Max` 钉进 `params.aseJMin/aseJMax`。
		--   为什么需要：原版 `jMin/jMax` 是本函数外层 `data()` 里**捕获一次**的 upvalue，
		--   之后别的 mod 改全局也影响不到它；而本脚本**从不写全局** ⇒ 新会话里全局回到
		--   base 默认 ±10（21 格），比 21 格长的车站会被引擎**静默丢弃**超出部分。
		--   必须同时写回全局：站房生成 `MakeMainBuildingModule` 直接读全局值
		--   （`trainstationutil.lua:325-326`）。
		--   没有这两个参数（老存档 / 原版车站从未换过资源）⇒ 什么都不做，行为与之前逐字一致。
		do
			local j1 = tonumber(params.aseJMin)
			local j2 = tonumber(params.aseJMax)
			if j1 ~= nil and j2 ~= nil and j2 > j1 then
				trainstationutil.stationYMin = j1
				trainstationutil.stationYMax = j2
				jMin, jMax = j1, j2
			end
		end
		-- local platformWidth = 5
		
		-- Layout and coordinate system:
		-- 		MMM
		-- -------------------
		-- -------------------
		--
		-- MMM = Main building
		-- --- = track or platform
		-- <-- left (negative y-axis) (positive j)
		-- --> right (positive y-axis) (positive j)
		-- ^ up (negative x-axis) (negative i)
		-- v down (positive x-axis) (positive i)
		-- Coord system:
		-- +--j->
		-- ¦
		-- i
		-- ¦
		-- ¦
		-- v
		local result = { }
		
		local function makeEmptyTrack(type)
			return { 
				type = "TRACK",
				params = {
					type =  type
				},
				edges = { },
				snapNodes = { },
				tag2nodes = { },
			}
		end
	
		result.models = { }
		result.slots = { }
		result.colliders = { }
		result.terrainAlignmentLists = { }
		result.groundFaces = { }
		result.dependentSlots = { }
		result.edgeLists = { 
			makeEmptyTrack("::/infrastructure/track/standard/standard.street_template"),
			makeEmptyTrack("::/infrastructure/track/standard/standard_catenary.street_template"),
			makeEmptyTrack("::/infrastructure/track/high_speed/high_speed.street_template"),
			makeEmptyTrack("::/infrastructure/track/high_speed/high_speed_catenary.street_template"),
		}
		result.edgeListHasCatenary = { false, true, false, true }
		result.setPlatformNumber = {}
		result.addPlatformCallback = function(i, j, callback) 
			if result.setPlatformNumber[i] == nil then result.setPlatformNumber[i] = {} end
			if result.setPlatformNumber[i][j] == nil then result.setPlatformNumber[i][j] = {} end
			table.insert(result.setPlatformNumber[i][j], callback)
		end
		result.platformCallback = function(i, j, left, n, station)
			if result.setPlatformNumber[i] ~= nil and result.setPlatformNumber[i][j] ~= nil then 
				for k, fn in pairs(result.setPlatformNumber[i][j]) do fn(left, n, station) end
			end
		end
		result.labelText = {}
		
	
		local countPlatforms = 0
		local countCargoPlatforms = 0
		local countTracks = 0
		for i, k in pairs(params.modules) do
			if k.metadata.track then countTracks = countTracks + 1 end
			if k.metadata.platform then countPlatforms = countPlatforms + 1 end
			if k.metadata.cargo_platform then countCargoPlatforms = countCargoPlatforms + 1 end
		end
		
		result.slotConfig = {

		}
		
		local backwardDist = 8
		-- [ASE] 宽度上限：原版这里是字面量 15（⇒ 宽度 25 格、可用列 16 列）。
		--   本「宽版车站」把它改成**读车站参数** `aseForwardDist`
		--   （由 ASE 的「宽度上限修改工具」在换资源时写入；换资源时其余参数原样照搬）。
		--   换算（单一来源，与 bg_ops.WIDE_WIDTH_OFFSET 一致）：
		--       宽度格数 = backwardDist(8) + forwardDist + 2 ⇒ forwardDist = 宽度 - 10
		--   缺省 / 非法值 ⇒ 15（= 原版上限，行为与原版车站逐字一致）。
		--   ⚠️ backwardDist 恒为 8（i 原点不动），长度机制一字未动（j 原点不动）
		--      ⇒ 原范围内所有 slotId 不变，params.modules 可以逐字照搬。
		local forwardDist = 15
		do
			local raw = tonumber(params.aseForwardDist)
			if raw ~= nil then
				local v = math.floor(raw + 0.5)
				if v < 8 then v = 8 end       -- 下限（宽度 18；滑块最小 25 ⇒ 正常用不到）
				if v > 89 then v = 89 end     -- 上限（宽度 99 = 滑块最大值）
				forwardDist = v
			end
		end
		
		local slotId2Coord = { }
		result.trackCoord2models = { }
		result.GetModuleAt = function(i, j)
			return params.modules[cargoPlatformSlotId + 1000 * i     + 10 * j    ] or
				params.modules[cargoPlatformSlotId + 1000 * (i-1)     + 10 * j    ] or
				params.modules[passengerPlatformSlotId + 1000 * i     + 10 * j    ] or
				params.modules[trackSlotId + 1000 * i     + 10 * j    ]
		end
		result.GetModuleAt2 = function(i, j)
			return params.modules[cargoPlatformSlotId + 1000 * i     + 10 * j    ] or
				params.modules[passengerPlatformSlotId + 1000 * i     + 10 * j    ] or
				params.modules[trackSlotId + 1000 * i     + 10 * j    ]
		end
		result.GetRoofAt = function(i, j)
			return params.modules[passengerPlatformRoofSlotId + 1000 * i     + 10 * j    ]
		end
		result.GetPlatformAddonAt = function(i, j)
			return params.modules[passengerPlatformAddonSlotId + 1000 * i     + 10 * j    ]
		end
		result.GetCoord = function(slotId)
			return slotId2Coord[slotId]
		end
		
		local function addSlot(i, j, baseSlotId, type, offset, spacing, replaceable)
			local id = baseSlotId + 1000 * i + 10 * j
			result.slots[#result.slots + 1] = {
				id = id,
				transf = transf.rotZYXTransl(vec3.degToRad(0.0, 0.0, 0.0), vec3.new(i * platformWidth + offset, j * platformLength, 0)),
				type = type,
				spacing = { platformWidth / 2 * spacing, platformWidth / 2 * spacing, platformLength / 2 - 0.5, platformLength / 2 - 0.5 },
				replaceable = replaceable,
			}
			slotId2Coord[id] = { i, j }
		end
		
		if not params.modules then params.modules = {} end

		result.connector = {}
		
		local minS = { }
		local maxS = { }
		local leftW = { }
		local rightW = { }
		
		for i = -backwardDist, forwardDist + 1 do
			result.trackCoord2models[i] = {}
			
			for j = jMin, jMax do
				result.trackCoord2models[i][j] = {}
				local mij = result.GetModuleAt(i, j)
				if mij or result.GetModuleAt(i, j+1) or result.GetModuleAt(i, j-1) or result.GetModuleAt(i+1, j) or result.GetModuleAt(i-1, j) or (i == 0 and j == 0) then
			
					addSlot(i, j, passengerPlatformSlotId, "passenger_platform", 0, 1, true)
					addSlot(i, j, trackSlotId, "track", 0, 1, true)

					local mod = result.GetModuleAt(i, j)
					
					if mod and mod.metadata.platform and mod.metadata.passenger_platform then
						local id = passengerPlatformSlotId + 1000 * i + 10 * j
						
						local id1 = passengerPlatformRoofSlotId + 1000 * i + 10 * j
						result.slots[#result.slots + 1] = {
							id = id1,
							transf = transf.rotZYXTransl(vec3.degToRad(0.0, 0.0, 0.0), vec3.new(i * platformWidth, j * platformLength, 2)),
							type = "passenger_platform_roof",
							spacing = { 0,0,0,0 },
							replaceable = true,
						}
						slotId2Coord[id1] = { i, j }
						
						local id2 = passengerPlatformAddonSlotId + 1000 * i + 10 * j
						if not mod.name:match("platform_passenger_stairs_") then -- old stairs logic legacy fix
							result.slots[#result.slots + 1] = {
								id = id2,
								transf = transf.rotZYXTransl(vec3.degToRad(0.0, 0.0, 0.0), vec3.new(i * platformWidth, j * platformLength, 2)),
								type = "passenger_platform_addon",
								spacing = { 0,0,0,0 },
								replaceable = true,
							}
							slotId2Coord[id2] = { i, j }
						end
						
						result.dependentSlots[id] = { id1, id2 }
					end
					if mod and mod.metadata.platform and mod.metadata.cargo_platform then
						local id = passengerPlatformSlotId + 1000 * i + 10 * j
						
						local id1 = passengerPlatformRoofSlotId + 1000 * i + 10 * j
						result.slots[#result.slots + 1] = {
							id = id1,
							transf = transf.rotZYXTransl(vec3.degToRad(0.0, 0.0, 0.0), vec3.new(i * platformWidth, j * platformLength, 2)),
							type = "cargo_platform_roof",
							spacing = { 0,0,0,0 },
							replaceable = true,
						}
						slotId2Coord[id1] = { i, j }
						
						local id2 = passengerPlatformAddonSlotId + 1000 * i + 10 * j
						result.slots[#result.slots + 1] = {
							id = id2,
							transf = transf.rotZYXTransl(vec3.degToRad(0.0, 0.0, 0.0), vec3.new(i * platformWidth, j * platformLength, 2)),
							type = "cargo_platform_addon",
							spacing = { 0,0,0,0 },
							replaceable = true,
						}
						slotId2Coord[id2] = { i, j }
						
						result.dependentSlots[id] = { id1, id2 }
					end
				end
				if mij or result.GetModuleAt(i, j+1) or result.GetModuleAt(i, j-1) or result.GetModuleAt(i+1, j+1) or result.GetModuleAt(i+1, j-1) 
					or result.GetModuleAt(i-1, j) or result.GetModuleAt(i+2, j) then
					addSlot(i, j, cargoPlatformSlotId, "cargo_platform", platformWidth / 2, 2, true)
				end
				
				if mij then
					if minS[j] == nil then minS[j] = i end
					maxS[j] = i
					if leftW[i] == nil then leftW[i] = j end
					rightW[i] = j
				end
			end
		end
		
		local mainBuildingSize = vec2.new(5, 12)
		local mainBuildingAddonSize = vec2.new(5, 8)
		
		local mainBuildingSlotSpacing1 = { 10, 5, 5, 5}
		local mainBuildingSlotSpacing2 = { 10, 5, 10, 10}
		local mainBuildingSlotSpacing3 = { 10, 5, 20, 20}
		
		result.occupied = {{}, {}, {}, {}}
		result.GetAddonAt = function(side, j, k)
			return result.occupied[side][(j-jMin)*4+k]
		end
		
		result.mainBuildingCoord = {}

		local cargoStation = {
			tag = 1,
		}

		for k, v in pairs(result) do
			cargoStation[k] = v
		end

		cargoStation.models = {}
		cargoStation.colliders = {}
		cargoStation.terrainAlignmentLists = {}
		cargoStation.groundFaces = {}
		cargoStation.labelText = {}
		cargoStation.laneLists = {}
		cargoStation.emissionEmitter = {}

		result.cargoStation = cargoStation

		local function addSlot(id, transf, type, spacing, buildingType)
			--if buildingType == 1 and (countTracks < 8 or countPlatforms < 8) then return end
			--if buildingType == 2 and (countTracks < 8 or countPlatforms < 8) then return end
			--if buildingType == 3 and (countTracks < 12 and countPlatforms < 12) then return end
			--if buildingType == 4 and (countTracks < 10 and countPlatforms < 10) then return end
			--if buildingType == 5 and (countTracks < 14 and countPlatforms < 14) then return end
			--if buildingType == 6 and (countTracks < 16 and countPlatforms < 16) then return end
		
			table.insert(result.slots, {
				id = id, 
				transf = transf, 
				type = type, 
				spacing = spacing,
				replaceable = true
			})
		end
		
		-- NON-HEAD SLOTS
		for j = jMin, jMax do
			if minS[j] ~= nil then
				local minDist = - minS[j] * platformWidth
				local pos = vec3.sub(mainBuildingPosition, vec3.new(minDist, 0, 0))
				
				local last = result.GetModuleAt(minS[j], j)
				if last and last.metadata.platform then
					for k = -2, minS[j+1] == nil and 2 or 1 do
						-- Allow shifting by removing 3000 offset
						local id = GetId(mainBuildingTag, throughBackTag, minS[j],j, k)
						
						local tf1 = transf.transl(vec3.add(pos, vec3.new(0, j * platformLength + k * 10 + 5, 0)))
						local tf2 = transf.transl(vec3.add(pos, vec3.new(0, j * platformLength + k * 10, 0)))
						
						-- MAIN
						addSlot(id, tf2, "rail_building_size2", mainBuildingSlotSpacing2, 2)
						addSlot(id+1, tf2, "rail_building_size3", mainBuildingSlotSpacing3, 3)
						-- SIDE
						if k < 2 then addSlot(id+5, tf1, "rail_building_size1", mainBuildingSlotSpacing1, 4) end
						-- addSlot(id+6, tf2, "rail_building_size2", mainBuildingSlotSpacing2, 5)
						-- addSlot(id+7, tf2, "rail_building_size3", mainBuildingSlotSpacing3, 6)
						
						local mod = params.modules[id] or params.modules[id+1] 
							or params.modules[id+5] or params.modules[id+6] or params.modules[id+7]
						if mod ~= nil then
							local data = {mod, minS[j]}
							for size = mod.metadata.span[1], mod.metadata.span[2] do
								result.occupied[1][(j-jMin)*4+k+size] = data
							end
							result.mainBuildingCoord[id] = { false, false, minS[j], j, k }
						end
					end
				end
			end
			if maxS[j] ~= nil then
				local maxDist = - maxS[j] * platformWidth
				local pos = vec3.sub(mainBuildingPosition, vec3.new(maxDist - 20, 0, 0))
			
				-- Blacklist non platforms
				local last = result.GetModuleAt(maxS[j], j)
				if last and last.metadata.platform then
					for k = -2, minS[j+1] == nil and 2 or 1 do
						-- Allow shifting by removing 3000 offset
						local id = GetId(mainBuildingTag, throughFrontTag, maxS[j], j, k)
						
						local tf1 = transf.rotZTransl(math.rad(180), vec3.add(pos, vec3.new(0, j * platformLength + k * 10 + 5, 0)))
						local tf2 = transf.rotZTransl(math.rad(180), vec3.add(pos, vec3.new(0, j * platformLength + k * 10, 0)))
						
						-- MAIN
						addSlot(id, tf2, "rail_building_size2", mainBuildingSlotSpacing2, 2)
						addSlot(id+1, tf2, "rail_building_size3", mainBuildingSlotSpacing3, 3)
						
						-- Side
						if k < 2 then addSlot(id+5, tf1, "rail_building_size1", mainBuildingSlotSpacing1, 4) end
						-- addSlot(id+6, tf2, "rail_building_size2", mainBuildingSlotSpacing2, 5)
						-- addSlot(id+7, tf2, "rail_building_size3", mainBuildingSlotSpacing3, 6)
						
						local mod = params.modules[id] or params.modules[id+1]
							or params.modules[id+5] or params.modules[id+6] or params.modules[id+7]
						if mod ~= nil then
							local data = { mod, maxS[j]}
							for size = mod.metadata.span[1], mod.metadata.span[2] do
								result.occupied[2][(j-jMin)*4+k+size] = data
							end
							result.mainBuildingCoord[id] = { false, true, maxS[j], j, k }
						end
					end
				end
			end	
		end	
		
		-- HEAD SLOTS
		-- Head station building slots
		for i = -backwardDist, forwardDist do
			-- Left when looking with station opposite to camera (negative j)
			--if leftW[i] ~= nil and maxS[leftW[i]] and maxS[leftW[i]] > i then
			for j = jMin, jMax do
				local pos = vec3.new(i * platformWidth + 2.5, j * platformLength - 0.5 * platformLength - 12.5, 0)
				local tf = transf.rotZTransl(math.rad(90), pos)
				
					-- Allow shifting by removing 20 offset
				local id = GetId(mainBuildingTag, headLeftTag, i, j)
				
				local function check(from, to)
					for k = from,to do
						if result.GetModuleAt(i+k, j) then return true end
					end
					return false
				end
				local size2l = check(0, 1)
				local size4l = check(-1, 2)
				local size8l = check(-3, 4)
				
				-- MAIN
				if size4l then addSlot(id, tf, "rail_building_size2", mainBuildingSlotSpacing2, 2) end
				if size8l then addSlot(id+1, tf, "rail_building_size3", mainBuildingSlotSpacing3, 3) end

				-- SIDE
				if size2l then addSlot(id+5, tf, "rail_building_size1", mainBuildingSlotSpacing1, 4) end
				-- if size4l then addSlot(id+6, tf, "rail_building_size2", mainBuildingSlotSpacing2, 5) end
				-- if size8l then addSlot(id+7, tf, "rail_building_size3", mainBuildingSlotSpacing3, 6) end
				
				local mod = params.modules[id] or params.modules[id+1] 
					or params.modules[id+5] or params.modules[id+6] or params.modules[id+7]
				if mod ~= nil then
					local data = { mod, j }
					local size = mod.metadata.span[2] - mod.metadata.span[1]
					for l = -size-1,size do
						result.occupied[3][i+l] = data
					end
					result.mainBuildingCoord[id] = { true, true, i, j }
				end
				
				local pos = vec3.new(i * platformWidth + 2.5, j * platformLength + 0.5 * platformLength + 12.5, 0)
			
				local tf = transf.rotZTransl(math.rad(-90), pos)
				
				-- Allow shifting by removing 20 offset
				local id = GetId(mainBuildingTag, headRightTag, i, j)
				
				local function check(from, to)
					for k = from,to do
						if result.GetModuleAt(i+k, j) then return true end
					end
					return false
				end
				local size2l = check(0, 1)
				local size4l = check(-1, 2)
				local size8l = check(-3, 4)
				
				-- MAIN
				if size4l then addSlot(id, tf, "rail_building_size2", mainBuildingSlotSpacing2, 2) end
				if size8l then addSlot(id+1, tf, "rail_building_size3", mainBuildingSlotSpacing3, 3) end
				
				-- SIDE
				if size2l then addSlot(id+5, tf, "rail_building_size1", mainBuildingSlotSpacing1, 4) end
				-- if size4l then addSlot(id+6, tf, "rail_building_size2", mainBuildingSlotSpacing2, 5) end
				-- if size8l then addSlot(id+7, tf, "rail_building_size3", mainBuildingSlotSpacing3, 6) end
				
				local mod = params.modules[id] or params.modules[id+1]
					or params.modules[id+5] or params.modules[id+6] or params.modules[id+7]
				if mod ~= nil then
					local data = { mod, j }
					local size = mod.metadata.span[2] - mod.metadata.span[1]
					for l = -size-1,size do
						result.occupied[4][i+l] = data
					end
					result.mainBuildingCoord[id] = { true, false, i, j }
				end
			end
		end
		
		-- Add stairs
		for j = jMin, jMax do
			if maxS[j] ~= nil then
				local last = result.GetModuleAt(maxS[j], j)
				if last and not last.metadata.track and not result.occupied[2][(j-jMin)*4+1]and not result.occupied[2][(j-jMin)*4+2] then	
					addSlot(stairsSlotId + 10 * j + 1,
							transf.rotZYXTransl(vec3.degToRad(0.0, 0.0, 0.0), vec3.new(maxS[j] * platformWidth + 2.5, j * platformLength, 0)),
							"rail_building_size4", {0,0,0,0})
				end
			end
			if minS[j] ~= nil then
				local first = result.GetModuleAt(minS[j], j)
				if first and not first.metadata.track and not result.occupied[1][(j-jMin)*4+1] and not result.occupied[1][(j-jMin)*4+2] then
					addSlot(stairsSlotId + 10 * j,
							transf.rotZYXTransl(vec3.degToRad(180.0, 0.0, 0.0), vec3.new(minS[j] * platformWidth - 2.5, j * platformLength, 0)),
							"rail_building_size4", {0,0,0,0})
				end
			end
		end
		
		result.cost = 0
		
		result.terminateConstructionHook = function()
		
			--local year = game.interface.getGameTime().date.year
			local year = params.year or 0
			local era = getEra(year)
			
			if params.modules == nil then
				return
			end
			
			-- Add connectors
			for i, k in pairs(result.connector) do
				local coordI = k[1]
				local coordJ = k[2]
				local l = k[3]
				local type = k[4]
				local id = "::/stations/rail/era_" .. era .. "/perron_5_head.mdl"
				local angle = 0
				local offsetX = 0
				local offsetY = 0
				local conn = {"conn", "perron_5_head" }
				
				if type == 0 then
					if l == 0 then
						angle = -90
						local mod = result.GetModuleAt(coordI, coordJ-1)
						if mod and (mod.metadata.passenger_platform or mod.metadata.cargo_platform) then 
							id = "::/stations/rail/era_" .. era .. "/perron_5_head_con.mdl"
							conn  = {"conn", "perron_5_head_con"}
						end
						offsetX = 0
						offsetY = -5
					elseif l == 7 then
						angle = 90
						local mod = result.GetModuleAt(coordI, coordJ+1)
						if mod and (mod.metadata.passenger_platform or mod.metadata.cargo_platform) then 
							id = "::/stations/rail/era_" .. era .. "/perron_5_head_con.mdl"
							conn  = {"conn", "perron_5_head_con"}
						end
					end
					
					if result.connector[1000 * (coordI+1) + 100 * coordJ + l] == nil then
						result.models[#result.models + 1] = { 
							id = "::/stations/rail/era_" .. era .. "/perron_5_end.mdl",
							transf =  transf.rotZTransl(math.rad(0), vec3.new(coordI * 5 + 2.5, coordJ * platformLength - 17.5 + l * 5, 0)),
							tag = ""
						}
					end
					if result.connector[1000 * (coordI-1) + 100 * coordJ + l] == nil then
						result.models[#result.models + 1] = { 
							id = "::/stations/rail/era_" .. era .. "/perron_5_end.mdl",
							transf =  transf.rotZTransl(math.rad(180), vec3.new(coordI * 5 - 2.5, coordJ * platformLength - 17.5 + l * 5, 0)),
							tag = ""
						}
					end
				else
					offsetX = 2.5
					offsetY = -2.5
					if result.connector[1000 * (coordI) + 100 * coordJ + l - 1] == nil 
						and (not result.GetModuleAt(coordI, coordJ-1) or not result.GetModuleAt(coordI, coordJ-1).metadata.platform) then
						result.models[#result.models + 1] = { 
							id = "::/stations/rail/era_" .. era .. "/perron_5_end.mdl",
							transf =  transf.rotZTransl(math.rad(-90), vec3.new(coordI * 5, coordJ * platformLength - 17.5 + l * 5 - 2.5, 0)),
							tag = ""
						}
					end
					if result.connector[1000 * (coordI) + 100 * coordJ + l + 1] == nil 
						and (not result.GetModuleAt(coordI, coordJ+1) or not result.GetModuleAt(coordI, coordJ+1).metadata.platform) then
						result.models[#result.models + 1] = { 
							id = "::/stations/rail/era_" .. era .. "/perron_5_end.mdl",
							transf =  transf.rotZTransl(math.rad(90), vec3.new(coordI * 5, coordJ * platformLength - 17.5 + l * 5 + 2.5, 0)),
							tag = ""
						}
					end
				end

				local transf = transf.rotZTransl(math.rad(angle), vec3.new(coordI * 5 + offsetX, coordJ * platformLength - 15 + l * 5 + offsetY, 0))

				if conn[1] and generatedData[conn[1]] and conn[2] and generatedData[conn[1]].curves[conn[2]] then
					local lane = laneutil.createLane(generatedData[conn[1]].curves[conn[2]], { "PERSON"} , 30, 30, false)
					lane.transf = transf
					table.insert(cargoStation.laneLists, lane)
				end
							
				result.models[#result.models + 1] = { 
					id = id,
					transf = transf,
					tag = ""
				}
				
				local faces = {   
					{coordI * 5 + 2.5, coordJ * platformLength - 20 + l * 5, 0},
					{coordI * 5 + 2.5, coordJ * platformLength - 15 + l * 5, 0},
					{coordI * 5 - 2.5, coordJ * platformLength - 15 + l * 5, 0},
					{coordI * 5 - 2.5, coordJ * platformLength - 20 + l * 5, 0},
				} 
				
				table.insert(result.terrainAlignmentLists, { type = "EQUAL", faces = { faces } })
				
					
				table.insert(result.groundFaces, {  
					face = faces,
					modes = {
						{
							type = "FILL",
							key = "::/terrain/materials/gravel_03/gravel_03.gtex"
						},
						{
							type = "STROKE_OUTER",
							key = "::/infrastructure/street/shared/street_border.gtex"
						},
					},
				})
				
				table.insert(result.colliders, collider_util_serialized.createBox(vec3.new(coordI * 5, coordJ * platformLength - 17.5 + l * 5, 4), vec3.new(2.5, 2.5, 5)))
			end
			
			
			local tgLeft = nil
			local tgRight = nil
			
			local cargoGroups = {}
			local cargoGroupCallbacks = {}
			
			local cumsum = {}
			local c = 0
			for i = 1, #result.edgeLists do
				cumsum[i] = c
				c = c + #result.edgeLists[i].edges
			end

			local edgeHasCatenary = function(edgeIndex)
				if not result.edgeListHasCatenary then
					log.error("edgeListHasCatenary not defined")
					return false
				end
				local sum = 0
				for i = 1, #result.edgeLists do
					local newSum = sum + #result.edgeLists[i].edges
					if edgeIndex < newSum then
						if result.edgeListHasCatenary[i] == nil then
							log.error("edgeListHasCatenary index not defined", "i = " .. i)
							return false
						end
						return result.edgeListHasCatenary[i]
					end
					sum = newSum
				end
				log.error("Invalid edge index", "edgeIndex = " .. edgeIndex)
				return false
			end

			local edgeTransportModes = function(edgeIndex)
				if edgeHasCatenary(edgeIndex) then
					return {"TRAIN", "ELECTRIC_TRAIN", "TRAM_TRACK", "ELECTRIC_TRAM_TRACK"}
				end
				return {"TRAIN", "TRAM_TRACK"}
			end
			
			--local headLeft = true
			--local headRight = true
			
			for i = -backwardDist, forwardDist+1 do
				local startIndexL = {}
				for j = jMin, jMax do
					local moduleHere = result.GetModuleAt(i, j)
					local j1l = 0
					if moduleHere and moduleHere.metadata.track and (result.trackCoord2models[i][j].left ~= nil or result.trackCoord2models[i][j].right ~= nil) then
						local left = result.GetModuleAt(i-1, j)
						local prevT = result.GetModuleAt(i, j-1)
						table.insert(startIndexL, j)
						
						local continueLeft = false
						if prevT and prevT.metadata.track then
							local prevL = result.GetModuleAt(i-1, j-1)
							if prevL and left and ((prevL.metadata.cargo_platform and left.metadata.cargo_platform) 
								or (prevL.metadata.passenger_platform and left.metadata.passenger_platform)) then
								local v = result.trackCoord2models[i][j].left
								for i = 1, #v.personEdges do table.insert(tgLeft.personEdges, v.personEdges[i]) end
								for i = 1, #v.personNodes do table.insert(tgLeft.personNodes, v.personNodes[i]) end
								table.insert(tgLeft.callbacks, function(n, station) result.platformCallback(i-1, j, true, n, station) end)
								local vno = result.trackCoord2models[i][j].nodeLeft[2]  + cumsum[result.trackCoord2models[i][j].nodeLeft[1]]
								local vnoCenter = result.trackCoord2models[i][j].nodeCenterLeft[2]  + cumsum[result.trackCoord2models[i][j].nodeCenterLeft[1]]
								table.insert(tgLeft.vehicleNodeOverrideList, vno)
								table.insert(tgLeft.vehicleNodeOverrideListCenter, vnoCenter)
								
								local specialization = left.metadata.specialization or "UNIVERSAL"
								local loadSpeed = left.metadata.specialization and left.metadata.specialization ~= "PASSENGERS" and left.metadata.specialization ~= "UNIVERSAL" and 2 or 1
								if tgLeft.specializations[specialization] == nil then
									tgLeft.specializations[specialization] = {
										length = 0,
										loadSpeed = loadSpeed,
									}
								end
								tgLeft.specializations[specialization].length = tgLeft.specializations[specialization].length + 40

								continueLeft = true
							end
						end
						if not continueLeft then
							if tgLeft ~= nil then
								local headStart = result.connector[1000 * (i) + 100 * (j-1) + 7]
								local headEnd = result.connector[1000 * (i) + 100 * (startIndexL[1]+1) + 0]
								
								local index = math.ceil(#tgLeft.vehicleNodeOverrideList / 2)
								if headStart then
									index = 1
								elseif headEnd then
									index = #tgLeft.vehicleNodeOverrideList
								end
				
								if #tgLeft.vehicleNodeOverrideListCenter % 2 == 0 and not headStart and not headEnd then
									tgLeft.vehicleNode = {-1, tgLeft.vehicleNodeOverrideListCenter[#tgLeft.vehicleNodeOverrideListCenter / 2 + 1]}
									tgLeft.transportModes = edgeTransportModes(tgLeft.vehicleNode[2])
								else
									tgLeft.vehicleNode = {-1, tgLeft.vehicleNodeOverrideList[index]}
									tgLeft.transportModes = edgeTransportModes(tgLeft.vehicleNode[2])
								end
								table.insert(cargoGroups, tgLeft)
								table.insert(cargoGroupCallbacks, tgLeft.callbacks)
								tgLeft = nil
								j1l = j1l + 1
							end
							if left and (left.metadata.cargo_platform or left.metadata.passenger_platform) then
								local vno = result.trackCoord2models[i][j].nodeLeft[2]  + cumsum[result.trackCoord2models[i][j].nodeLeft[1]]
								local vnoCenter = result.trackCoord2models[i][j].nodeCenterLeft[2]  + cumsum[result.trackCoord2models[i][j].nodeCenterLeft[1]]
								tgLeft = { 
									callbacks = { function(n, station) result.platformCallback(i-1, j, true, n, station) end },
									personEdges = result.trackCoord2models[i][j].left.personEdges,
									personNodes = result.trackCoord2models[i][j].left.personNodes,
									vehicleNodeOverrideList = { vno }, 
									vehicleNodeOverrideListCenter = { vnoCenter }, 
									cargo = left.metadata.cargo_platform,
									passengers = left.metadata.passenger_platform,
									specializations = {},
									tag = 100 * j1l + 2 * i,
								}

								local specialization = left.metadata.specialization or "UNIVERSAL"
								local loadSpeed = left.metadata.specialization and left.metadata.specialization ~= "PASSENGERS" and left.metadata.specialization ~= "UNIVERSAL" and 2 or 1
								if tgLeft.specializations[specialization] == nil then
									tgLeft.specializations[specialization] = {
										length = 0,
										loadSpeed = loadSpeed,
									}
								end
								tgLeft.specializations[specialization].length = tgLeft.specializations[specialization].length + 40

								startIndexL = {}
							end
						end
					end
				end
			
				if tgLeft ~= nil then
					local headStart = startIndexL[1] and result.connector[1000 * (i) + 100 * (startIndexL[1]-2) + 7]
					local headEnd = startIndexL[#startIndexL] and result.connector[1000 * (i) + 100 * (startIndexL[#startIndexL]+1) + 0]
					
					local index = math.ceil(#tgLeft.vehicleNodeOverrideList / 2)
					if headStart then
						index = 1
					elseif headEnd then
						index = #tgLeft.vehicleNodeOverrideList
					end
					
					if #tgLeft.vehicleNodeOverrideListCenter % 2 == 0 and not headStart and not headEnd then
						tgLeft.vehicleNode = {-1, tgLeft.vehicleNodeOverrideListCenter[#tgLeft.vehicleNodeOverrideListCenter / 2 + 1]}
						tgLeft.transportModes = edgeTransportModes(tgLeft.vehicleNode[2])
					else
						tgLeft.vehicleNode = {-1, tgLeft.vehicleNodeOverrideList[index]}
						tgLeft.transportModes = edgeTransportModes(tgLeft.vehicleNode[2])
					end
					table.insert(cargoGroups, tgLeft)
					table.insert(cargoGroupCallbacks, tgLeft.callbacks)
					tgLeft = nil
				end
			
				local startIndexR = {}
				for j = jMin, jMax do
					local moduleHere = result.GetModuleAt(i, j)
					local j1r = 0
					if moduleHere and moduleHere.metadata.track and (result.trackCoord2models[i][j].left ~= nil or result.trackCoord2models[i][j].right ~= nil) then
						local right = result.GetModuleAt(i+1, j)
						local prevT = result.GetModuleAt(i, j-1)
						table.insert(startIndexR, j)
						
						local continueRight = false
						if prevT and prevT.metadata.track then
							local prevR = result.GetModuleAt(i+1, j-1)
							if prevR and right and ((prevR.metadata.cargo_platform and right.metadata.cargo_platform) 
								or (prevR.metadata.passenger_platform and right.metadata.passenger_platform)) then
								local v = result.trackCoord2models[i][j].right
								for i = 1, #v.personEdges do table.insert(tgRight.personEdges, v.personEdges[i]) end
								for i = 1, #v.personNodes do table.insert(tgRight.personNodes, v.personNodes[i]) end
								table.insert(tgRight.callbacks, function(n, station) result.platformCallback(i+1, j, false, n, station) end)
								local vno = result.trackCoord2models[i][j].nodeRight[2] + cumsum[result.trackCoord2models[i][j].nodeRight[1]]
								local vnoCenter = result.trackCoord2models[i][j].nodeCenterRight[2] + cumsum[result.trackCoord2models[i][j].nodeCenterRight[1]]
								table.insert(tgRight.vehicleNodeOverrideList, vno)
								table.insert(tgRight.vehicleNodeOverrideListCenter, vnoCenter)

								local specialization = right.metadata.specialization or "UNIVERSAL"
								local loadSpeed = right.metadata.specialization and right.metadata.specialization ~= "PASSENGERS" and right.metadata.specialization ~= "UNIVERSAL" and 2 or 1
								if tgRight.specializations[specialization] == nil then
									tgRight.specializations[specialization] = {
										length = 0,
										loadSpeed = loadSpeed,
									}
								end
								tgRight.specializations[specialization].length = tgRight.specializations[specialization].length + 40

								continueRight = true
							end
						end
						if not continueRight then
							if tgRight ~= nil then
								local headStart = result.connector[1000 * (i) + 100 * (j-1) + 7]
								local headEnd = result.connector[1000 * (i) + 100 * (startIndexR[1]+1) + 0]
								
								local index = math.ceil(#tgRight.vehicleNodeOverrideList / 2)
								if headStart then
									index = 1
								elseif headEnd then
									index = #tgRight.vehicleNodeOverrideList
								end
							
								if #tgRight.vehicleNodeOverrideListCenter % 2 == 0 and not headStart and not headEnd then
									tgRight.vehicleNode = {-1, tgRight.vehicleNodeOverrideListCenter[#tgRight.vehicleNodeOverrideListCenter / 2]}
									tgRight.transportModes = edgeTransportModes(tgRight.vehicleNode[2])
								else
									tgRight.vehicleNode = {-1, tgRight.vehicleNodeOverrideList[index]}
									tgRight.transportModes = edgeTransportModes(tgRight.vehicleNode[2])
								end
								table.insert(cargoGroups, tgRight)
								table.insert(cargoGroupCallbacks, tgRight.callbacks)
								tgRight = nil
								j1r = j1r + 1
							end
							if right and (right.metadata.cargo_platform or right.metadata.passenger_platform) then
								local vno = result.trackCoord2models[i][j].nodeRight[2] + cumsum[result.trackCoord2models[i][j].nodeRight[1]]
								local vnoCenter = result.trackCoord2models[i][j].nodeCenterRight[2] + cumsum[result.trackCoord2models[i][j].nodeCenterRight[1]]
								tgRight = {
									callbacks = { function(n, station) result.platformCallback(i+1, j, false, n, station) end },
									personEdges = result.trackCoord2models[i][j].right.personEdges,
									personNodes = result.trackCoord2models[i][j].right.personNodes,
									vehicleNodeOverrideList = { vno }, 
									vehicleNodeOverrideListCenter = { vnoCenter }, 
									cargo = right.metadata.cargo_platform,
									passengers = right.metadata.passenger_platform,
									specializations = {},
									tag = 100 *j1r + 2 * i + 1,
								}

								local specialization = right.metadata.specialization or "UNIVERSAL"
								local loadSpeed = right.metadata.specialization and right.metadata.specialization ~= "PASSENGERS" and right.metadata.specialization ~= "UNIVERSAL" and 2 or 1
								if tgRight.specializations[specialization] == nil then
									tgRight.specializations[specialization] = {
										length = 0,
										loadSpeed = loadSpeed,
									}
								end
								tgRight.specializations[specialization].length = tgRight.specializations[specialization].length + 40

								startIndexR = {}
							end
						end
					end
				end
			
				if tgRight ~= nil then
					local headStart = startIndexR[1] and result.connector[1000 * (i) + 100 * (startIndexR[1]-2) + 7]
					local headEnd = startIndexR[#startIndexR] and result.connector[1000 * (i) + 100 * (startIndexR[#startIndexR]+1) + 0]
					
					local index = math.ceil(#tgRight.vehicleNodeOverrideList / 2)
					if headStart then
						index = 1
					elseif headEnd then
						index = #tgRight.vehicleNodeOverrideList
					end
				
					if #tgRight.vehicleNodeOverrideListCenter % 2 == 0 and not headStart and not headEnd then
						tgRight.vehicleNode = {-1, tgRight.vehicleNodeOverrideListCenter[#tgRight.vehicleNodeOverrideListCenter / 2]}
						tgRight.transportModes = edgeTransportModes(tgRight.vehicleNode[2])
					else
						tgRight.vehicleNode = {-1, tgRight.vehicleNodeOverrideList[index]}
						tgRight.transportModes = edgeTransportModes(tgRight.vehicleNode[2])
					end
					table.insert(cargoGroups, tgRight)
					table.insert(cargoGroupCallbacks, tgRight.callbacks)
					tgRight = nil
				end
			end

			local passCap = 0
			local cargoCap = 0
			passCap, cargoCap = modulesutil.getStationPoolCapacities(params.modules, result)
			local stationComfortFactor = modulesutil.getStationPoolComfortFactor(params.modules, result)

			local moduleEmissions =  modulesutil.getModulesEmissions(params.modules, result)

			if #cargoGroups > 0 then
				local c = 0
				for i = 1, #cargoGroups do
					for k,fn in pairs(cargoGroupCallbacks[i]) do fn(i, c) end

					local cargoTransferSpeeds = {}

					local isOnlyUniversal = true
					local universalLength = 0
					for cargoClass, specialization in pairs(cargoGroups[i].specializations) do
						table.insert(cargoTransferSpeeds,
							{
								cargoTypeSet = {
									cargoClassesIncluded = {cargoClass},
								},
								loadSpeedModifier = specialization.loadSpeed,
								length = specialization.length
							}
						)
						if specialization ~= "UNIVERSAL" then
							isOnlyUniversal = false
						else
							universalLength = specialization.length
						end
					end

					if isOnlyUniversal then
						table.insert(cargoTransferSpeeds,
							{
								cargoTypeSet = {
									cargoClassesIncluded = {"PASSENGERS"},
								},
								loadSpeedModifier = 1,
								length = universalLength
							}
						)
					end
					
					cargoGroups[i].cargoTransferSpeeds = cargoTransferSpeeds
					if #cargoGroups[i].cargoTransferSpeeds > 0 then
						cargoGroups.cargo = true
					end
					cargoGroups[i].comfortFactor = 1 + stationComfortFactor
				end

				local station = { 
					terminals = cargoGroups, 
					pool = { 
						edges = modulesutil.getStationPoolEdges(result, true),
						capacity = passCap
					}
				}
				for i = 1, #cargoGroups do
					for k,fn in pairs(cargoGroupCallbacks[i]) do fn(i, c) end
				end
				c = c+1
				result.cargoStation.station = station
				result.cargoStation.metadata = { emissions = {
					{noise = moduleEmissions.noise, pollution = moduleEmissions.pollution}, -- base
					{noise = moduleEmissions.noise * 2, pollution = moduleEmissions.pollution * 2}, -- crowded
				} }
			end
			
			if #result.models + #result.cargoStation.models == 0 then
				table.insert(result.models, { 
					id = "::/assets/markers/marker_exclamation.mdl",
					transf = transf.transl(vec3.new(10.0, 0.0, .0)),
				})
			end
			if #result.terrainAlignmentLists + #result.cargoStation.terrainAlignmentLists == 0 then
				result.terrainAlignmentLists = {
					{ 
						type = "LESS", faces = { {
							{10.1, -0.1,  0.0, 1.0},
							{10.1, 0.1,  0.0, 1.0},
							{9.9, 0.1,  0.0, 1.0},
							{9.9, -0.1,  0.0, 1.0},
						} } 
					}
				}
			end

			local mainSubconstruction = result.cargoStation

			result.subconstructions = { }

			for k, v in pairs(result.models) do
				table.insert(mainSubconstruction.models, v)
			end
			for k, v in pairs(result.colliders) do
				table.insert(mainSubconstruction.colliders, v)
			end
			for k, v in pairs(result.terrainAlignmentLists) do
				table.insert(mainSubconstruction.terrainAlignmentLists, v)
			end
			for k, v in pairs(result.groundFaces) do
				table.insert(mainSubconstruction.groundFaces, v)
			end

			if #result.cargoStation.models > 0 then
				table.insert(result.subconstructions, result.cargoStation)
			end

			constructionutil.addStationCapacities(result.cargoStation)

			constructionutil.addCatchmentCircles(result.cargoStation.station, result.cargoStation.station, params.modules, result.slots)

			modulesutil.addAutoSnap(params, result)

			local legacytransportnetworks = require "::/scripts/construction/legacytransportnetworks.lua"
			legacytransportnetworks.addLaneLists(result, true)
			-- [ASE] 钩子里才把 params.modules 的模块名灌进 result.models ⇒ 这里必须再兜一次
			qualifyBaseResources(result)
		end

		-- [ASE] updateFn 阶段产出的槽位 / 连接器 / 边列表路径也一并补 ::（幂等）
		qualifyBaseResources(result)
		return result
	end
}

end
