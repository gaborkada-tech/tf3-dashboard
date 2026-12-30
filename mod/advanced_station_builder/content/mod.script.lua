-- Advanced Station Builder's stations do not snap to tracks nearby. A menu entry of the mod builds the game's own
-- station and the mod's throat and passthrough tracks as two constructions, and the game snaps each of them on its
-- own: a station whose open track ends caught an existing track would be moved away from its throats and
-- passthrough tracks. The game's station script marks those ends as snap nodes (trainstationutil.makeTrack, called
-- by the track modules), so its update function is wrapped here: for a station of this mod, whose params carry
-- MARKER (station.script.lua), the snap nodes are dropped once the modules have added theirs. Every other station
-- is left as it is; without the mod, the station is the game's own again.

local MARKER = "advancedStationBuilder"
local STATION_SCRIPT = "modular_station.script"

local wrapped = { }
local logged = false

local function withoutSnapNodes(result)
	local hook = result.terminateConstructionHook
	result.terminateConstructionHook = function(...)
		local value
		if hook then
			value = hook(...)
		end
		for _, list in ipairs(result.edgeLists or { }) do
			list.snapNodes = { }
		end
		return value
	end
end

local function wrap(fileName, data)
	if type(data) ~= "table" or type(data.updateFn) ~= "function" or wrapped[data]
		or not string.find(tostring(fileName), STATION_SCRIPT, 1, true) then
		return data
	end
	local updateFn = data.updateFn
	data.updateFn = function(captureParams, params, ...)
		local result = updateFn(captureParams, params, ...)
		if type(params) == "table" and params[MARKER] == 1 and type(result) == "table" then
			local ok, problem = pcall(withoutSnapNodes, result)
			if not ok then
				print("Advanced Station Builder: the station's snap nodes were left: " .. tostring(problem))
			elseif not logged then
				logged = true
				print("Advanced Station Builder: no snap nodes for this mod's stations (" .. tostring(fileName) .. ")")
			end
		end
		return result
	end
	wrapped[data] = true
	return data
end

function data()
	return {
		runFn = function(captureParams, settings, allModParams)
			addModifier("loadScript", wrap)
		end,
	}
end
