-- Where everything of a station lies, worked out from the settings: the rows of platforms and tracks, the modules
-- of the game's own modular train station, its main buildings and the point the game places it by, and the
-- passthrough tracks (ordinary track, not part of the station). Plain Lua without the game's API, so that the
-- menu, the free tracks and the tools all use the very same rules.
--
-- Coordinates are those of the game's modular station (stations/rail/modular_station.script.lua): the tracks run
-- along y; row i of the station lies at x = 5 * i, segment j of 40 m at y = 40 * j; the station tracks lie at
-- z = 0. The station's rows may lie from -8 to 16 (a cargo platform, two rows wide, has its slot in its first
-- row and may reach row 17). The near side (main buildings, street) is towards -x, the far side towards +x.
--
-- A terminus (kind passenger_terminus or cargo_terminus) is the same station with its one main building in an end
-- slot of the game's ("head" slots, beyond the last segment at one end and facing away from it), as the game's own
-- terminus has it; the game itself lays the platform across the tracks' ends in front of the building. A terminus
-- has no passthrough tracks.

local layout = { }

local ROW = 5
local SEGMENT = 40
local FIRST_ROW, LAST_ROW = -8, 16

-- the settings (values are their position in the menu, from 1)
layout.PASSENGER, layout.CARGO = "passenger", "cargo"
layout.PASSENGER_TERMINUS, layout.CARGO_TERMINUS = "passenger_terminus", "cargo_terminus"
layout.NO_PASSTHROUGH = 1
layout.NEAR, layout.MIDDLE, layout.FAR, layout.OUTER = 1, 2, 3, 4
layout.DEFAULT, layout.SINGLE, layout.ONE_SIDE, layout.BOTH_SIDES = 1, 2, 3, 4
layout.LEFT_END, layout.CENTER, layout.RIGHT_END = 1, 2, 3
layout.ROOFS_NONE, layout.ROOFS_DEFAULT, layout.ROOFS_STANDARD, layout.ROOFS_SPECIAL = 1, 2, 3, 4
layout.MAX_TRACKS = { passenger = 14, cargo = 12, passenger_terminus = 14, cargo_terminus = 12 }
layout.MIN_SEGMENTS, layout.MAX_SEGMENTS = 2, 21

-- How far in front of its slot a main building has the point that is under the mouse while the station is placed
-- and that snaps to streets (metadata.snapPoint of main_building_<size>_<variant>.module), by size and variant.
local SNAP_DISTANCE = {
	{ era_a = 16, era_b = 17, era_c = 16.5, cargo = 16 },
	{ era_a = 20, era_b = 20, era_c = 20, cargo = 20 },
	{ era_a = 35, era_b = 35, era_c = 35, cargo = 35 },
}
-- Main buildings 1 and 2 take a slot of 20 m (code 0 in the slot number), 3 one of 40 m (code 1).
local SIZE_CODE = { 0, 0, 1 }
local HALF_WIDTH = { 10, 10, 20 }
-- A passthrough track beyond buildings on the far side keeps this far from the point the buildings' street
-- connection reaches (their snap point) to its middle.
local BEYOND_BUILDINGS = 7
-- How far beyond the end of the last segment the game puts the slot of a terminus's main building (its head slots,
-- modular_station.script.lua; the platform across the tracks' ends lies between).
local HEAD_SLOT = 12.5

layout.ROW, layout.SEGMENT = ROW, SEGMENT

function layout.era(year)
	return (year or 2000) >= 1990 and "c" or (year or 2000) >= 1950 and "b" or "a"
end

local function clamp(value, low, high, default)
	value = math.floor(tonumber(value) or default)
	return math.max(low, math.min(high, value))
end

-- The settings, read from the params of the menu with every value in range.
function layout.settings(kind, params)
	local s = {
		kind = kind,
		cargo = kind == layout.CARGO or kind == layout.CARGO_TERMINUS,
		terminus = kind == layout.PASSENGER_TERMINUS or kind == layout.CARGO_TERMINUS,
	}
	s.tracks = clamp(params.tracks, 1, layout.MAX_TRACKS[kind], 2)
	s.segments = clamp(params.length, 1, layout.MAX_SEGMENTS - 1, 3) + 1
	s.passthrough = clamp(params.passthrough, 1, 3, 1) - 1
	s.position = clamp(params.passthroughPosition, 1, 4, layout.MIDDLE)
	s.buildingSize = clamp(params.buildingSize, 1, 3, 2)
	s.buildings = clamp(params.buildings, 1, 4, layout.DEFAULT)
	-- The menu's Buildings: Default, or one main building, small, medium, or large. (The buildings lined along one
	-- side or both are not offered in the menu; `buildings` and `buildingSize` still choose them, for the tools.)
	if params.buildingChoice ~= nil then
		local choice = clamp(params.buildingChoice, 1, 4, 1)
		s.buildings = choice == 1 and layout.DEFAULT or layout.SINGLE
		s.buildingSize = math.max(1, choice - 1)
	end
	-- Default: the game's own choice, its main building by the number of tracks
	if s.buildings == layout.DEFAULT then
		s.buildingSize = s.tracks < 3 and 1 or (s.tracks < 6 and 2 or 3)
	end
	s.buildingPosition = clamp(params.buildingPosition, 1, 3, 2)
	if s.terminus then
		-- one main building, with no side buildings beside it, at the Right End (-y): the game's own terminus. (The
		-- menu offers no building settings for a terminus; `buildingChoice` and `buildingPosition`, 1 Left End or
		-- 2 Right End, still choose for the tools.) No passthrough tracks.
		if s.buildings ~= layout.DEFAULT then
			s.buildings = layout.SINGLE
		end
		s.buildingPosition = clamp(params.buildingPosition, 1, 2, 2) == 1 and layout.LEFT_END or layout.RIGHT_END
		s.passthrough = 0
	end
	s.specialization = clamp(params.specialization, 1, 5, 1)
	s.trackType = clamp(params.trackType, 1, 3, 1)
	s.catenary = clamp(params.catenary, 1, 2, 1)
	s.year = tonumber(params.year) or 2000
	-- Platform Roofs: None, Default (as the game's own station), Standard, or Special (the curved roof, which the
	-- game has only from 1990 on: before, its value reads as Standard)
	s.roofs = clamp(params.platformRoofs, 1, 4, layout.ROOFS_DEFAULT)
	if s.roofs == layout.ROOFS_SPECIAL and layout.era(s.year) ~= "c" then
		s.roofs = layout.ROOFS_STANDARD
	end
	-- Near, Middle, Far: between the two tracks of a pair inside the station. With one track there is no pair:
	-- the setting is grayed out then (station.script.lua) and the passthrough tracks lie outside.
	s.inside = s.passthrough > 0 and s.position ~= layout.OUTER and s.tracks >= 2
	return s
end

-- Whether the Position of the passthrough tracks applies to these settings (for the menu).
function layout.passthroughPositionApplies(params)
	return (tonumber(params.passthrough) or 1) > 1 and (tonumber(params.tracks) or 2) >= 2
end

-- Whether the settings of the throat apply (for the menu; the throat itself is not built yet).
function layout.throatApplies(params)
	return (tonumber(params.throat) or 1) > 1
end

-- The throat's Design: 1 Directional, 2 Fan, 3 Parallel. A terminus's menu offers only Fan and Parallel (its first
-- and second value): with a Directional throat a train that came in on one line track could only leave on it again.
function layout.design(params, terminus)
	if terminus then
		return clamp(params.throatDesign, 1, 2, 1) + 1
	end
	return clamp(params.throatDesign, 1, 3, 2)
end

-- The rows across the station, from the near side: a list of { kind = "platform" | "track" | "free", width }.
-- As in the game's own menu: a platform, then the tracks, a platform after every second track; a platform on the
-- far side after an odd last track too when buildings stand there. Passthrough tracks inside the station lie
-- between the two tracks of a pair that have no platform between them: the pair nearest the main building (Near),
-- the middle one, or the farthest (Far). With s.mirrored (the station is placed by a building on the far side,
-- layout.plan) the pairs count from the far side.
local function rowsOf(s, tracks)
	local platform = s.cargo and 2 or 1
	local rows = { { kind = "platform", width = platform } }
	local pairCount = math.floor(tracks / 2)
	local pair = nil
	if s.inside then
		pair = s.position == layout.NEAR and 1 or (s.position == layout.FAR and pairCount or math.ceil(pairCount / 2))
		if s.mirrored then
			pair = pairCount + 1 - pair
		end
	end
	for k = 1, tracks do
		rows[#rows + 1] = { kind = "track", width = 1, number = k }
		if pair ~= nil and k == 2 * pair - 1 then
			for _ = 1, s.passthrough do
				rows[#rows + 1] = { kind = "free", width = 1 }
			end
		end
		if k % 2 == 0 or (k == tracks and s.buildings == layout.BOTH_SIDES) then
			rows[#rows + 1] = { kind = "platform", width = platform }
		end
	end
	return rows
end

-- The rows of a station with this many tracks, and the first row they start in (nil when they do not fit the
-- station's grid). The last row a module may lie in: a track or a passenger platform up to 16; a cargo platform
-- (two rows) has its slot in its first row, up to 16; with buildings on the far side the station must end in row
-- 16 at most, or the game puts their slots into the platform.
local function fit(s, tracks)
	local rows = rowsOf(s, tracks)
	local width = 0
	for _, row in ipairs(rows) do
		width = width + row.width
	end
	local lastLimit = LAST_ROW
	if rows[#rows].kind == "platform" and s.cargo and s.buildings ~= layout.BOTH_SIDES then
		lastLimit = LAST_ROW + 1
	end
	local first = math.min(0, lastLimit - (width - 1))
	return rows, first >= FIRST_ROW and first or nil, width, lastLimit - FIRST_ROW + 1
end

-- The most station tracks that fit the station's grid with the other settings as they are (the Station Tracks
-- slider is limited to it, see limits.lua).
function layout.widestTracks(kind, params)
	local s = layout.settings(kind, params)
	for tracks = layout.MAX_TRACKS[kind], 1, -1 do
		local _, first = fit(s, tracks)
		if first ~= nil then
			return tracks
		end
	end
	return 1
end

-- The whole plan of a station: rows (with their row numbers), extent along the station, main buildings.
-- `fits` tells whether the tracks asked for fit the station's grid with the other settings; when they do not
-- (`problem` says why), the plan has as many tracks as fit: the game must always be given a station to build, and
-- the menu moves the Station Tracks slider to that number a moment later.
function layout.plan(kind, params)
	local s = layout.settings(kind, params)
	local plan = { settings = s }
	local rows, first, width, room = fit(s, s.tracks)
	plan.fits = first ~= nil
	if not plan.fits then
		plan.problem = string.format("%d tracks are %d rows wide; the station grid has room for %d", s.tracks, width, room)
		s.tracks = layout.widestTracks(kind, params)
		s.inside = s.inside and s.tracks >= 2
		rows, first = fit(s, s.tracks)
	end
	local r = first
	for _, row in ipairs(rows) do
		row.row = r
		r = r + row.width
	end
	plan.rows = rows
	plan.firstRow = first
	-- the last row the station covers (the game's maxS: a cargo platform counts with both its rows)
	plan.lastRow = r - 1

	plan.firstSegment = -math.floor((s.segments - 1) / 2)
	plan.lastSegment = plan.firstSegment + s.segments - 1
	plan.yMin = plan.firstSegment * SEGMENT - SEGMENT / 2
	plan.yMax = plan.lastSegment * SEGMENT + SEGMENT / 2

	plan.variant = s.cargo and "cargo" or "era_" .. layout.era(s.year)
	plan.snapDistance = SNAP_DISTANCE[s.buildingSize][plan.variant]

	-- main buildings: { far, y } with y the middle of the building along the station
	local half = HALF_WIDTH[s.buildingSize]
	local mains = { }
	plan.sides = { }
	if s.terminus then
		-- in the head slot of the end (the game's own terminus: its first segment, towards -y), in the row across the
		-- station that the game's createTemplateFn works out (about the middle of the station's rows, counted from
		-- its first)
		local mul = s.cargo and 2 or 1
		local counted = (math.floor((s.tracks + 1) / 2) + 1) * mul + 1 + s.tracks
		local row = plan.firstRow + math.floor(counted / 2) - 1
		local left = s.buildingPosition == layout.LEFT_END
		local j = left and plan.lastSegment or plan.firstSegment
		local toward = left and 1 or -1
		mains[1] = {
			head = true,
			far = false,
			toward = toward,
			row = row,
			segment = j,
			x = ROW * row + ROW / 2,
			y = SEGMENT * j + toward * (SEGMENT / 2 + HEAD_SLOT),
			id = 3400000 + (left and 400000 or 300000) + 1000 * row + 20 * j + SIZE_CODE[s.buildingSize],
		}
	elseif s.buildings == layout.SINGLE or s.buildings == layout.DEFAULT then
		-- one main building in the middle (Default: with the game's side buildings around it); at an end, the whole
		-- set of them flush with the end of the platforms
		local c = (plan.yMin + plan.yMax) / 2
		mains[1] = { far = false, y = c }
		if s.buildings == layout.DEFAULT then
			plan.sides = layout.sideBuildings(s, plan.variant, c)
		end
		local lo, hi = c - half, c + half
		for _, b in ipairs(plan.sides) do
			lo, hi = math.min(lo, b.middle - b.half), math.max(hi, b.middle + b.half)
		end
		local shift = 0
		if s.buildingPosition == layout.LEFT_END then
			shift = plan.yMax - hi
		elseif s.buildingPosition == layout.RIGHT_END then
			shift = plan.yMin - lo
		end
		mains[1].y = c + shift
		for _, b in ipairs(plan.sides) do
			b.y, b.middle = b.y + shift, b.middle + shift
			b.id = 3400000 + 3000 * plan.firstRow + b.y + b.code
		end
	else
		for y = plan.yMin + half, plan.yMax - half, 2 * half do
			mains[#mains + 1] = { far = false, y = y }
		end
		if s.buildings == layout.BOTH_SIDES then
			for y = plan.yMin + half, plan.yMax - half, 2 * half do
				mains[#mains + 1] = { far = true, y = y }
			end
		end
	end
	local base = 3400000
	for _, m in ipairs(mains) do
		if m.head then
			-- (worked out above)
		elseif m.far then
			m.id = base + 200000 + 3000 * plan.lastRow + m.y + SIZE_CODE[s.buildingSize]
			m.x = ROW * plan.lastRow + 10
		else
			m.id = base + 3000 * plan.firstRow + m.y + SIZE_CODE[s.buildingSize]
			m.x = ROW * plan.firstRow - 10
		end
	end
	plan.mains = mains
	plan.halfWidth = half
	-- The building the game places the station by. With buildings on both sides it is as often one on the far side:
	-- the station is then turned around, and the side the player places it from is the far side of these
	-- coordinates. Near, Far, and Outer (and the throat's ends and sides, throat.lua) follow the side it is placed
	-- from, so the station is `mirrored` then. (The rows of the passthrough tracks move, the building slots do not:
	-- the station is as wide as before.)
	plan.placing = layout.placingBuilding(plan, layout.modules(plan))
	plan.mirrored = plan.placing.far and true or false
	if plan.mirrored and s.inside then
		s.mirrored = true
		plan.rows = (fit(s, s.tracks))
		local r2 = first
		for _, row in ipairs(plan.rows) do
			row.row = r2
			r2 = r2 + row.width
		end
	end
	return plan
end

local MODULES = "::/stations/rail/modular_station/"
local TRACK_NAMES = { "simple", "standard", "high_speed" }
local SPECIALIZATION = { "", "_liquid", "_bulk", "_flatbed", "_goods" }

-- The station's modules: { [slot] = module name }.
function layout.modules(plan)
	local s = plan.settings
	local era = "era_" .. layout.era(s.year)
	local result = { }
	local trackName = TRACK_NAMES[s.trackType]
	local trackModule = "::/trainstation___/infrastructure/track/" .. trackName .. "/" .. trackName
		.. (s.catenary == 2 and "_catenary" or "") .. ".street_template"
	local middle = plan.firstSegment + math.floor((plan.lastSegment - plan.firstSegment) / 2)
	-- Platform roofs and stairs as the game's own station has them (its createTemplateFn): a roof on every piece
	-- but the two at the ends (on all of them up to 4 pieces), stairs in the middle piece and, from 5 pieces on, in
	-- the second piece from each end; with the large era C building, the curved roof over the middle piece (the
	-- middle two when there are an even number of pieces).
	local roof = MODULES .. "platform_passenger_roof_" .. era .. ".module"
	local curvedRoof = (era == "era_c" and s.buildingSize == 3)
		and MODULES .. "platform_passenger_roof_curved_" .. era .. ".module" or roof
	local evenCount = s.segments % 2 == 0
	-- (Platform Roofs other than Default: no roof, or the same roof on every piece)
	local allRoofs = s.roofs == layout.ROOFS_STANDARD and roof
		or s.roofs == layout.ROOFS_SPECIAL and MODULES .. "platform_passenger_roof_curved_" .. era .. ".module"
		or nil
	-- A terminus has them as the game's own terminus (createTemplateFn, its head branch), counted from the end with
	-- the building: stairs in the piece at that end, in the middle piece (counted from there), and from 5 pieces on
	-- in the second piece from the open end; a roof on every piece but the one at the open end (on all of them up to
	-- 2 pieces); with the large era C building the curved roof over the piece at the building's end.
	local L = s.segments - 1
	local function fromBuilding(j)
		return plan.mains[1].toward < 0 and j - plan.firstSegment or plan.lastSegment - j
	end
	local function roofAt(j)
		if s.roofs ~= layout.ROOFS_DEFAULT then
			return allRoofs
		end
		if s.terminus then
			local d = fromBuilding(j)
			if d ~= L or d <= 1 then
				return d == 0 and curvedRoof or roof
			end
			return nil
		end
		if (j ~= plan.firstSegment and j ~= plan.lastSegment) or s.segments <= 4 then
			local curved = j == middle or (evenCount and j == middle + 1)
			return curved and curvedRoof or roof
		end
		return nil
	end
	local function stairsAt(j)
		if s.terminus then
			local d = fromBuilding(j)
			return d == math.floor(L / 2) or d == 0 or (L > 3 and d == L - 1)
		end
		return j == middle or (s.segments > 4 and (j == plan.firstSegment + 1 or j == plan.lastSegment - 1))
	end
	for _, row in ipairs(plan.rows) do
		local i = row.row
		for j = plan.firstSegment, plan.lastSegment do
			if row.kind == "track" then
				result[8400000 + 1000 * i + 10 * j] = trackModule
			elseif row.kind == "platform" and s.cargo then
				result[6400000 + 1000 * i + 10 * j] = MODULES .. "platform_cargo_" .. era .. SPECIALIZATION[s.specialization] .. ".module"
			elseif row.kind == "platform" then
				result[7400000 + 1000 * i + 10 * j] = MODULES .. "platform_passenger_" .. era .. ".module"
				result[10400000 + 1000 * i + 10 * j] = roofAt(j)
				if stairsAt(j) then
					result[10800000 + 1000 * i + 10 * j] = MODULES .. "addon_platform_passenger_stairs_" .. era .. ".module"
				end
			end
		end
	end
	local building = MODULES .. "main_building_" .. s.buildingSize .. "_" .. plan.variant .. ".module"
	for _, m in ipairs(plan.mains) do
		result[m.id] = building
	end
	for _, b in ipairs(plan.sides or { }) do
		result[b.id] = b.module
	end
	return result
end

-- The side buildings the game's own station puts beside its main building (Buildings: Default), as its
-- createTemplateFn does (stations/rail/modular_station/modular_station.script.lua): by the size of the main
-- building and the length of the station, each { y = where its slot is along the station, code = the slot's size
-- code (5: 10 m, 0: 20 m, 1: 40 m), module, middle, half = half its length }, for a main building at c.
-- (The game's station goes up to 320 m; longer ones get its set for 320 m. Its length there is one less than its
-- number of 40 m segments.)
function layout.sideBuildings(s, variant, c)
	local level = s.buildingSize
	local L = s.segments - 1
	local era = variant ~= "cargo"
	local i = era and 2 or 0
	-- { 40 m steps, 10 m steps, size } from the main building, as the game lists them
	local list = { }
	local function add(j, k, size)
		list[#list + 1] = { j, k, size }
	end
	if level >= 3 then
		if L > 5 then
			add(2, i, 1); add(-2, -1 - i, 1); add(2, -1 + i, 2); add(-2, 1 - i, 2)
			add(1, 1 + i, 2); add(-1, -1 - i, 2); add(1, -1 + i / 2, 3); add(-1, 1 - i / 2, 3)
		elseif L > 4 then
			add(2, -2 + i, 1); add(-2, 1 - i, 1); add(1, 1 + i, 2); add(-1, -1 - i, 2)
			add(1, -1 + i / 2, 3); add(-1, 1 - i / 2, 3)
		elseif L > 3 then
			add(1, 0, 1); add(-1, -1, 1); add(1, -1, 2); add(-1, 1, 2)
		elseif L > 1 then
			add(1, -1, 2); add(-1, 1, 2)
		end
	elseif level >= 2 then
		if L > 4 then
			add(0, 2, 2); add(-1, 2, 2); add(1, -1, 1); add(-1, 0, 1)
		elseif L > 2 then
			add(0, 1, 1); add(0, -2, 1)
		end
	else
		if L > 2 then
			add(0, 1, 1); add(0, -2, 1)
		end
		if L > 4 then
			add(0, 2, 1); add(-1, 1, 1)
		end
	end
	local result = { }
	for _, b in ipairs(list) do
		local j, k, size = b[1], b[2], b[3]
		local y = c + 40 * j + 10 * k
		local code, half, middle
		if size == 1 then
			code, half, middle = 5, 5, y + 5
		elseif size == 2 then
			code, half, middle = 0, 10, y
		else
			-- (the cargo station's is a 20 m building)
			code, half, middle = era and 1 or 0, era and 20 or 10, y
		end
		result[#result + 1] = { y = y, code = code, half = half, middle = middle,
			module = MODULES .. "side_building_" .. size .. "_" .. variant .. ".module" }
	end
	return result
end

-- The main building the game places the station by: of several, the one that `pairs` meets last in a table of
-- the station's modules filled in the order of their slot numbers (modulesutil.addAutoSnap keeps the last one it
-- comes across; seen in the game 2026-10-16 for 1 to 84 main buildings, both sides, every size and length).
function layout.placingBuilding(plan, modules)
	if #plan.mains == 1 then
		return plan.mains[1]
	end
	local byId = { }
	for _, m in ipairs(plan.mains) do
		byId[m.id] = m
	end
	local ids = { }
	for id in pairs(modules) do
		ids[#ids + 1] = id
	end
	table.sort(ids)
	local filled = { }
	for _, id in ipairs(ids) do
		filled[id] = true
	end
	local last
	for id in pairs(filled) do
		if byId[id] ~= nil then
			last = byId[id]
		end
	end
	return last
end

-- Where a main building's snap point is in the station's coordinates: x, y, and which way it faces (the angle of
-- the snap point's own x axis): near side buildings face -x, far side ones +x, a terminus's the way its end lies
-- (its slot is turned a quarter, and the snap point with it).
function layout.snapOf(plan, main)
	local d = plan.snapDistance
	if main.head then
		return main.x, main.y + main.toward * d, main.toward < 0 and 0 or -math.pi
	end
	if main.far then
		return main.x + d, main.y, math.pi / 2
	end
	return main.x - d, main.y, -math.pi / 2
end

-- The passthrough tracks: their x and the y they run from and to (exactly the station's length).
function layout.passthrough(plan)
	local s = plan.settings
	local xs = { }
	if s.passthrough == 0 then
		return xs
	end
	if s.inside then
		for _, row in ipairs(plan.rows) do
			if row.kind == "free" then
				xs[#xs + 1] = ROW * row.row
			end
		end
	elseif plan.mirrored then
		-- placed from the far side: beyond the buildings on the near side of these coordinates, the far side to
		-- the player
		local front = ROW * plan.firstRow - 10 - plan.snapDistance - BEYOND_BUILDINGS
		local x = math.floor(front / ROW) * ROW
		for k = 1, s.passthrough do
			xs[k] = x - ROW * (k - 1)
		end
		table.sort(xs)
	else
		-- beyond the far side: next to its last row, or beyond the buildings standing there
		local x = ROW * (plan.lastRow + 1)
		if s.buildings == layout.BOTH_SIDES then
			local front = ROW * plan.lastRow + 10 + plan.snapDistance + BEYOND_BUILDINGS
			x = math.ceil(front / ROW) * ROW
		end
		for k = 1, s.passthrough do
			xs[k] = x + ROW * (k - 1)
		end
	end
	return xs
end

-- the longest piece of a passthrough track
layout.MAX_PIECE = 100

-- The edges of the passthrough tracks in the form of an edge list (two entries per edge, { position, tangent }),
-- in pieces of at most MAX_PIECE.
function layout.edges(plan)
	local edges = { }
	local MAX_PIECE = layout.MAX_PIECE
	for _, x in ipairs(layout.passthrough(plan)) do
		local from, to = plan.yMin, plan.yMax
		local pieces = math.ceil((to - from) / MAX_PIECE)
		for k = 1, pieces do
			local y0 = from + (to - from) * (k - 1) / pieces
			local y1 = from + (to - from) * k / pieces
			edges[#edges + 1] = { { x, y0, 0 }, { 0, y1 - y0, 0 } }
			edges[#edges + 1] = { { x, y1, 0 }, { 0, y1 - y0, 0 } }
		end
	end
	return edges
end

return layout
