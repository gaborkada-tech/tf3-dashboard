-- The scripts behind the menu entries (passenger_station_*.metacon.tl, cargo_station.metacon.tl, and the terminus
-- entries passenger_terminus_*.metacon.tl and cargo_terminus.metacon.tl, whose kind is passenger_terminus or
-- cargo_terminus):
--   - <kind>TemplateFn tells the game what an entry builds: the game's own modular train station with the modules
--     of layout.lua, and the passthrough tracks (tracks_<kind>.con) when there are any;
--   - <kind>TracksFn is the update function of the passthrough tracks: ordinary track, every node free, placed by
--     the same point as the station;
--   - the check functions gray out settings that do not apply.

local layout = require "advanced_station_builder::/stations/advanced_station_builder/layout.lua"
local throat = require "advanced_station_builder::/stations/advanced_station_builder/throat.lua"
local param_util = require "::/scripts/construction/param_util.tl"
local transf = require "::/scripts/mat4.tl"
local vec3 = require "::/scripts/vec3.tl"

local STATION = "::/stations/rail/modular_station/modular_station.con"
local TRACKS = "advanced_station_builder::/stations/advanced_station_builder/tracks_"

-- a few lines in the log, one for every new problem
local logged, logCount = { }, 0
local function note(text)
	if not logged[text] and logCount < 30 then
		logged[text] = true
		logCount = logCount + 1
		print("Advanced Station Builder: " .. text)
	end
end

-- What a menu entry builds. The game stops with an error when a template gives it no construction at all, so
-- there is always a station: with the default settings should the settings themselves fail, and with as many
-- tracks as fit when the settings ask for a station too wide for the grid (layout.plan; the menu moves the
-- Platform Tracks slider back to that number, limits.lua).
local function template(kind, params)
	local ok, plan = pcall(layout.plan, kind, params)
	if not ok then
		note("the station could not be worked out: " .. tostring(plan))
		plan = layout.plan(kind, { year = params.year })
	elseif not plan.fits then
		note("too wide, built with " .. plan.settings.tracks .. " tracks: " .. plan.problem)
	end
	-- (the station gets the entry's settings, as it would without params, and the marker that keeps it from snapping:
	-- mod.script.lua)
	local stationParams = { }
	for k, v in pairs(params) do
		stationParams[k] = v
	end
	stationParams.advancedStationBuilder = 1
	local constructions = {
		{
			constructionFileName = STATION,
			modules = layout.modules(plan),
			params = stationParams,
		},
	}
	if #layout.passthrough(plan) > 0 or #throat.endsOf(plan, params) > 0 then
		constructions[2] = {
			constructionFileName = TRACKS .. kind .. ".con",
			modules = { },
		}
	end
	return { constructions = constructions }
end

-- The results of the last few calls of the tracks function, by kind and settings: the game asks again for settings
-- it has had before (a slider dragged back over its values, the entry opened again), and a station's throats take up
-- to a quarter of a second to work out. Kept in memory while the game runs (each of its Lua states that calls the
-- function has its own); every call gets a copy of its own.
local KEPT_RESULTS = 16
local kept = { }

-- (every setting is a number; anything that is not a number, string, or boolean is left out of the key)
local function settingsKey(kind, params)
	local parts = { }
	for k, v in pairs(params) do
		local t = type(v)
		if t == "number" or t == "string" or t == "boolean" then
			parts[#parts + 1] = tostring(k) .. "=" .. tostring(v)
		end
	end
	table.sort(parts)
	return kind .. ": " .. table.concat(parts, " ")
end

local function copy(value)
	if type(value) ~= "table" then
		return value
	end
	local result = { }
	for k, v in pairs(value) do
		result[k] = copy(v)
	end
	return result
end

local function tracksOf(kind, params)
	local result = {
		models = { },
		edgeLists = { },
		groundFaces = { },
		cost = 0,
	}
	local ok, problem = pcall(function()
		local plan = layout.plan(kind, params)
		local edges = layout.edges(plan)
		local throatEdges, made = throat.ofStation(plan, params)
		for _, e in ipairs(throatEdges) do
			edges[#edges + 1] = e
		end
		local signals = { }
		for _, m in ipairs(made) do
			for _, signal in ipairs(m.signals) do
				signals[#signals + 1] = signal.position
			end
		end
		if #edges == 0 then
			return
		end
		-- Every node free, and none snaps: the game snaps each construction of a menu entry on its own, so open ends
		-- that snapped to a track nearby would move these tracks away from the station, which stays under the mouse.
		-- (Positions to a hundredth of a millimeter: where a throat's track goes on as a passthrough track the two
		-- meet in the very same place.)
		local freeNodes = { }
		for _, e in ipairs(edges) do
			local p = e[1]
			-- (+ 0.0: no -0, which would be a place of its own in the count)
			e[1] = { tonumber(string.format("%.5f", p[1])) + 0.0, tonumber(string.format("%.5f", p[2])) + 0.0, tonumber(string.format("%.5f", p[3])) + 0.0 }
		end
		edges = throat.joinPassthrough(plan, edges, signals)
		for i = 1, #edges do
			freeNodes[i] = i - 1
		end
		-- The game places a construction so that its snap point is under the mouse, turned the way the snap point
		-- is. The station's is that of a main building (modulesutil.addAutoSnap); the tracks get the same one, or
		-- they would be placed by their own origin and lie somewhere else.
		local main = layout.placingBuilding(plan, layout.modules(plan))
		local x, y, angle = layout.snapOf(plan, main)
		result.snapPoint = {
			transf = transf.rotZTransl(angle, vec3.new(x, y, 0)),
			snapToBaseEdgeTypes = { "STREET" },
		}
		result.edgeLists[1] = {
			type = "TRACK",
			params = { type = param_util.getRailTrackTypes(plan.settings.catenary == 2)[plan.settings.trackType] },
			edges = edges,
			snapNodes = { },
			freeNodes = freeNodes,
		}
	end)
	if not ok then
		-- (an error here would be repeated for every frame of the preview)
		note("the passthrough tracks and throats could not be worked out: " .. tostring(problem))
	end
	return result
end

local function tracks(kind, params)
	local key = settingsKey(kind, params)
	for i, entry in ipairs(kept) do
		if entry.key == key then
			-- (the latest last)
			table.remove(kept, i)
			kept[#kept + 1] = entry
			return copy(entry.result)
		end
	end
	local result = tracksOf(kind, params)
	kept[#kept + 1] = { key = key, result = copy(result) }
	if #kept > KEPT_RESULTS then
		table.remove(kept, 1)
	end
	return result
end

local function enabled(yes)
	return yes and "Enabled" or "Disabled"
end

function data()
return {
	passengerTemplateFn = function(captureParams, params)
		return template(layout.PASSENGER, params)
	end,
	cargoTemplateFn = function(captureParams, params)
		return template(layout.CARGO, params)
	end,
	passengerTracksFn = function(captureParams, params)
		return tracks(layout.PASSENGER, params)
	end,
	cargoTracksFn = function(captureParams, params)
		return tracks(layout.CARGO, params)
	end,
	passenger_terminusTemplateFn = function(captureParams, params)
		return template(layout.PASSENGER_TERMINUS, params)
	end,
	cargo_terminusTemplateFn = function(captureParams, params)
		return template(layout.CARGO_TERMINUS, params)
	end,
	passenger_terminusTracksFn = function(captureParams, params)
		return tracks(layout.PASSENGER_TERMINUS, params)
	end,
	cargo_terminusTracksFn = function(captureParams, params)
		return tracks(layout.CARGO_TERMINUS, params)
	end,

	-- Position of the passthrough tracks: only with passthrough tracks, and only with two station tracks or more
	-- (with one there is no middle).
	passthroughPositionEnabledFn = function(scriptParams, params)
		return enabled(layout.passthroughPositionApplies(params))
	end,
	-- The design, line tracks, Line At, Min. Radius, and signals of the throat: only with a throat.
	throatEnabledFn = function(scriptParams, params)
		return enabled(layout.throatApplies(params))
	end,
	-- Line At: with passthrough tracks the line runs straight into them, wherever they are; a Directional throat
	-- (with two line tracks) meets the middle of the station. (The terminus entries pass { terminus = true }: their
	-- Design has no Directional, layout.design.)
	lineAtEnabledFn = function(scriptParams, params)
		local design = layout.design(params, scriptParams and scriptParams.terminus)
		return enabled(layout.throatApplies(params) and (tonumber(params.passthrough) or 1) == 1
			and (design ~= 1 or (tonumber(params.lineTracks) or 2) == 1))
	end,
	-- Design: with two line tracks. With one (always a fan to each side) it is hidden, and a grayed-out row that
	-- shows Fan takes its place (designOneLineEnabledFn); where the game cannot hide settings reliably that row is
	-- not there (menu.lua), and Design is only grayed out.
	designEnabledFn = function(scriptParams, params)
		-- (with one line track the other row stands in whether or not there is a throat: both are grayed out
		-- without one)
		local oneLine = (tonumber(params.lineTracks) or 2) == 1
		if oneLine and params.throatDesignOneLine ~= nil then
			return "Hidden"
		end
		return enabled(layout.throatApplies(params) and not oneLine)
	end,
	designOneLineEnabledFn = function(scriptParams, params)
		return (tonumber(params.lineTracks) or 2) == 1 and "Disabled" or "Hidden"
	end,
	-- Flip mirrors the throat: it matters where the line meets one side of the station, and for a Parallel throat
	-- (whose two sides need not be alike).
	flipEnabledFn = function(scriptParams, params)
		-- (one line track: a fan to each side)
		local design = (tonumber(params.lineTracks) or 2) == 1 and 2
			or layout.design(params, scriptParams and scriptParams.terminus)
		return enabled(layout.throatApplies(params)
			and (tonumber(params.lineAt) or 1) == 2 and (tonumber(params.passthrough) or 1) == 1 and design ~= 1)
	end,

}
end
