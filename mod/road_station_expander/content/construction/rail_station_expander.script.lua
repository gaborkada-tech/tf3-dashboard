--[[
  Road Station Expander - train stations (passenger / cargo, through / terminus)

  The game's modular train station picks the size of the main building from
  the track count only (1-2 tracks small, 3-5 medium, 6-8 large). This is the
  game's own createTemplateFn (stations/rail/modular_station/
  modular_station.script.lua), unchanged except for the main building size,
  which can be chosen with the "Main Building" setting (rse_main_building).
  Auto (default) builds exactly the game's station. All modules are the
  game's own, so the station can be edited after building as usual.
]]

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

-- Specialization suffixes as in the game (1 Universal .. 5 Goods)
local RAIL_SPEC_SUFFIX = { "", "_liquid", "_bulk", "_flatbed", "_goods" }

-- Cargo platforms of a station with this many tracks (game layout)
local function cargoPlatforms(tracks)
	return 1 + math.floor((tracks or 1) / 2)
end

local createTemplateFn = function(captureParams, paramsIn)
	local result = {}
	local params = {}
	for k, v in pairs(paramsIn) do params[k] = v end

	if not params.trackType then params.trackType = 1 end
	if not params.catenary then params.catenary = 1 end

	-- Road&Rail Station Expander: never fail on missing or unexpected values
	-- (e.g. from another mod); fall back to the game's defaults instead.
	local lmapCheck = { 0, 1, 2, 3, 5, 7, 9 }
	if type(params.length) ~= "number" or lmapCheck[params.length + 1] == nil then params.length = 3 end   -- 160 m
	-- rse_modules: station length given directly in 40 m modules (from other
	-- station mods' length settings), replaces the length setting
	local directL = nil
	if type(params.rse_modules) == "number" and params.rse_modules >= 1 and params.rse_modules <= 21 then
		directL = math.floor(params.rse_modules) - 1
	end
	if type(params.tracks) ~= "number" or params.tracks < 1 then params.tracks = 1 end
	if params.tracks > 8 then params.tracks = 8 end
	if type(params.templateIndex) ~= "number" then params.templateIndex = 0 end
	if type(params.year) ~= "number" then params.year = 2000 end

	--local cargo = params.type == 1
	--local head = params.head == 1
	local cargo = params.templateIndex >= 6
	local head = params.templateIndex % 2 == 1
	local year = params.year
	local era = getEra(year)
	local specialization = ""
	local variant = cargo and "cargo" or "era_" .. era
	
	local lmap = { 0, 1, 2, 3, 5, 7, 9 }
	params.length = directL or lmap[params.length + 1]
	
	local s = params.length and -math.floor(params.length / 2) or 0
	local e = params.length and math.ceil(params.length / 2) or 0
	local even = (e - s) % 2 == 0
	
	-- Road Station Expander: main building size (rse_main_building)
	--   1 = Auto (game: 1-2 tracks small, 3-5 medium, 6-8 large), 2 = Small, 3 = Medium, 4 = Large
	local level = 3
	local choice = params.rse_main_building or 1
	if choice >= 2 and choice <= 4 then
		level = choice - 1
	elseif params.tracks < 3 then
		level = 1
	elseif params.tracks < 6 then
		level = 2
	end
	-- Position along a through station (rse_building_pos): 1 = Centre (game),
	-- 2 = Left end, 3 = Right end (as seen from the building side). Side buildings only with Auto size in the
	-- centre (game behaviour); a chosen size or an end position gets the main
	-- building alone.
	local position = params.rse_building_pos or 1
	-- Side buildings as in the game (by length and building size), with every
	-- size and position (user wish r53); at an end they line up inwards.
	local sideBuildings = true
	local offset = level == 3 and 1 or 0
	local mbModule = "/stations/rail/modular_station/main_building_" .. level .. "_" .. variant .. ".module"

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
			if params.catenary == 1 and params.trackType == 1 then result[id] = "/trainstation___/infrastructure/track/simple/simple.street_template"
			elseif params.catenary == 1 and params.trackType == 2 then result[id] = "/trainstation___/infrastructure/track/standard/standard.street_template"
			elseif params.catenary == 1 and params.trackType == 3 then result[id] = "/trainstation___/infrastructure/track/high_speed/high_speed.street_template"
			elseif params.catenary == 2 and params.trackType == 1 then result[id] = "/trainstation___/infrastructure/track/simple/simple_catenary.street_template"
			elseif params.catenary == 2 and params.trackType == 2 then result[id] = "/trainstation___/infrastructure/track/standard/standard_catenary.street_template"
			elseif params.catenary == 2 and params.trackType == 3 then result[id] = "/trainstation___/infrastructure/track/high_speed/high_speed_catenary.street_template"
			end
		end
	end
	local function AddCargo(i, s, e)
		-- Road Station Expander: own type per cargo platform (rse_rspec_<p>),
		-- platforms numbered from the main building outwards (rows 0, 4, 8, 12, 16)
		local spec = specialization
		local own = params["rse_rspec_" .. (math.floor(i / 4) + 1)] or 1
		if own >= 2 and own <= 6 then spec = RAIL_SPEC_SUFFIX[own - 1] end
		for j = s,e do result[GetId(platformTag, cargoTag, i, j)] = "/stations/rail/modular_station/platform_cargo_era_" .. era .. spec .. ".module" end
	end
	local function AddPassenger(i, s, e)
		local center = math.floor((e - s) / 2) + s
		local dist = e - s
		local roofModule = "/stations/rail/modular_station/platform_passenger_roof_era_" .. era .. ".module"
		local curvedRoofModule = (level == 3 and era == "c") 
			and "/stations/rail/modular_station/platform_passenger_roof_curved_era_" .. era .. ".module" 
			or roofModule
		local underpassModule = "/stations/rail/modular_station/addon_platform_passenger_stairs_era_" .. era .. ".module" 
		local platformModule = "/stations/rail/modular_station/platform_passenger_era_" .. era .. ".module" 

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

		return "/stations/rail/modular_station/side_building_" .. level .. "_" .. variant .. ".module", offset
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
		-- The game's layout around a centred main building: slot origin y = 40 j + 10 k
		-- (= building centre); ids are mainBuildingSlotId + y + offset.
		local sides = {}
		local function place(j, kk, o, m)
			sides[#sides + 1] = { y = 40 * j + 10 * kk, o = o, m = m }
		end
		if not sideBuildings then
			-- main building only
		elseif level >= 3 then
			local i = (variant == "era_a" or variant == "era_c" or variant == "era_b") and 2 or 0
			if params.length > 5 then
				local m, o = GetSideModuleAndOffset(variant, level - 2)
				place(2, k+0+i, o, m)
				place(-2, k-1-i, o, m)
				local m, o = GetSideModuleAndOffset(variant, level - 1)
				place(2, k-1+i, o, m)
				place(-2, k+1-i, o, m)
				local m, o = GetSideModuleAndOffset(variant, level - 1)
				place(1, k+1+i, o, m)
				place(-1, k-1-i, o, m)
				local m, o = GetSideModuleAndOffset(variant, level)
				place(1, k-1+i/2, o, m)
				place(-1, k+1-i/2, o, m)
			elseif params.length > 4 then
				local m, o = GetSideModuleAndOffset(variant, level - 2)
				place(2, k-2+i, o, m)
				place(-2, k+1-i, o, m)
				local m, o = GetSideModuleAndOffset(variant, level - 1)
				place(1, k+1+i, o, m)
				place(-1, k-1-i, o, m)
				local m, o = GetSideModuleAndOffset(variant, level)
				place(1, k-1+i/2, o, m)
				place(-1, k+1-i/2, o, m)
			elseif params.length > 3 then
				local m, o = GetSideModuleAndOffset(variant, level - 2)
				place(1, k, o, m)
				place(-1, k-1, o, m)
				local m, o = GetSideModuleAndOffset(variant, level - 1)
				place(1, k-1, o, m)
				place(-1, k+1, o, m)
			elseif params.length > 1 then
				local m, o = GetSideModuleAndOffset(variant, level - 1)
				place(1, k-1, o, m)
				place(-1, k+1, o, m)
			end
		elseif level >= 2 then
			if params.length > 4 then
				local m, o = GetSideModuleAndOffset(variant, 2)
				place(0, k+2, o, m)
				place(-1, k+2, o, m)
				local m, o = GetSideModuleAndOffset(variant, 1)
				place(1, k-1, o, m)
				place(-1, k+0, o, m)
			elseif params.length > 2 then
				local m, o = GetSideModuleAndOffset(variant, 1)
				place(0, k+1, o, m)
				place(0, k-2, o, m)
			end
		else
			if params.length > 2 then
			local m, o = GetSideModuleAndOffset(variant, 1)
				place(0, k+1, o, m)
				place(0, k-2, o, m)
			end
			if params.length > 4 then
			local m, o = GetSideModuleAndOffset(variant, 1)
				place(0, k+2, o, m)
				place(-1, k+1, o, m)
			end
		end
		local mainY = 10 * k
		if position == 2 or position == 3 then
			-- Main building at an end: the game's whole group (main building with its
			-- side buildings, exactly as the game places them) is moved to that end,
			-- so the side buildings stay attached (r54; r53 lined them up and left gaps).
			local first, last = 40 * s - 20, 40 * e + 20
			local function halfOf(m, isMain)
				if isMain then return (level == 3) and 20 or 10 end
				return m:find("side_building_3_", 1, true) and 20 or 10
			end
			local lo, hi = mainY - halfOf(mbModule, true), mainY + halfOf(mbModule, true)
			for _, b in ipairs(sides) do
				local h = halfOf(b.m, false)
				if b.y - h < lo then lo = b.y - h end
				if b.y + h > hi then hi = b.y + h end
			end
			-- Seen from the building side (verified in game): Left = the
			-- station's last end (+y), Right = its first end (-y).
			local shift = (position == 3) and (first - lo) or (last - hi)
			shift = 10 * math.floor(shift / 10 + 0.5)
			if hi - lo > last - first then shift = 0 end   -- longer than the station: keep it centred
			result[mainBuildingSlotId + mainY + shift + offset] = mbModule
			for _, b in ipairs(sides) do
				result[mainBuildingSlotId + b.y + shift + b.o] = b.m
			end
		else
			result[mainBuildingSlotId + mainY + offset] = mbModule
			for _, b in ipairs(sides) do
				result[mainBuildingSlotId + b.y + b.o] = b.m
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
end

-- Hidden template: the same modules, built as the game's own station.
-- Module names get "::" in front: in a mod's template "/..." would point into the mod.
local GAME_STATION_CON = "::/stations/rail/modular_station/modular_station.con"
local function metaTemplateFn(captureParams, params)
	local p = {}
	for k, v in pairs(params or {}) do p[k] = v end
	p.templateIndex = p.rse_templateIndex or p.templateIndex or 0
	-- The game's templates come in era pairs (through, terminus): 0-1 era A,
	-- 2-3 B, 4-5 C, cargo 6-7 A, 8-9 B, 10-11 C. Normally only the templates of
	-- the current era are offered; with a mod that unlocks older/newer stations
	-- (e.g. All Stations) the chosen template decides the era, so the year is
	-- moved into that template's era (like the game's own year ranges).
	local eraIndex = math.floor((p.templateIndex % 6) / 2)
	-- Building era chosen in the side window (rse_era 2..4 = era A / B / C)
	if type(p.rse_era) == "number" and p.rse_era >= 2 and p.rse_era <= 4 then eraIndex = p.rse_era - 2 end
	local year = type(p.year) == "number" and p.year or 2000
	if eraIndex == 0 and year >= eraBStart then year = eraBStart - 1
	elseif eraIndex == 1 and year < eraBStart then year = eraBStart
	elseif eraIndex == 1 and year >= eraCStart then year = eraCStart - 1
	elseif eraIndex == 2 and year < eraCStart then year = eraCStart end
	-- remember the era year with the station when it differs from the current
	-- era, so later edits keep it (era wrapper in mod.script)
	local currentYear = type(p.year) == "number" and p.year or year
	if getEra(year) ~= getEra(currentYear) then p.rse_year = year else p.rse_year = nil end
	p.year = year
	local modules = createTemplateFn(captureParams, p)
	local fixed, n = {}, 0
	for slot, name in pairs(modules) do
		if type(name) == "string" and name:sub(1, 1) == "/" then name = "::" .. name end
		fixed[slot] = name
		n = n + 1
	end
	-- params go with the station (rse_year above; the rest as the menu gave them)
	local stored = {}
	for k, v in pairs(p) do stored[k] = v end
	stored.year = currentYear
	return { constructions = { { modules = fixed, constructionFileName = GAME_STATION_CON, params = stored } } }
end

function data()
  return {
    createTemplateFn = createTemplateFn,
    metaTemplateFn = metaTemplateFn,
  }
end
