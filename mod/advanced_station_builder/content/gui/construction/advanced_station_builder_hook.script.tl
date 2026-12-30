-- The Station Tracks slider of a station of this mod follows the other settings (limits.lua). No recipe is
-- replaced: the menu's functions are wrapped here because this is where a mod's script is called before the
-- construction menu is built. Each wrapper hands everything else on to the function it wraps, unchanged, so that
-- other mods that wrap the same functions keep working.
-- Runtime-only: the base scripts are required inside the function so that no base-game GUI dependencies are pulled
-- in while the mod's resources are only scanned.
local LIMITS = "advanced_station_builder::/stations/advanced_station_builder/limits.lua"

-- What failed in a wrapper's own part, written to the game's log once each (the menu's function goes on working)
local reported : {string : boolean} = {}
local function report(what : string, ok : boolean, problem : any)
	if not ok and not reported[what] then
		reported[what] = true
		log.message("Advanced Station Builder: " .. what .. " failed, the game's own is used: " .. tostring(problem))
	end
end

-- The menu's functions that the Station Tracks slider needs, wrapped the first time the menu asks for its
-- constructions, not while the interface is being loaded: by then the menu's own modules are loaded, so nothing of
-- the game is required out of its order here. Each is wrapped once for the whole run of the game (the modules stay
-- loaded when another game is loaded, and this file may be run again), and whatever goes wrong in a wrapper's own
-- part, the menu's function is still called.
local function hookMenu(util : {string : any})
	-- The label of the Station Tracks slider as the menu shows it, in the language of the game: taken from the
	-- settings of this mod's entries as they come by (a row gets the label of its setting, not its key).
	local tracksNames : {string : boolean} = { [_("Station Tracks")] = true }

	-- The menu calls getActionParams with the settings and a reference to its settings panel every time it takes
	-- them over; limits.lua notes them, and moves the slider from the step of its plugin
	-- (advanced_station_builder_limits.script.tl). Should the function not be there in a later version of the
	-- game, the slider stays as set and the station is built with the tracks that fit.
	local getActionParams = util.getActionParams as function(...: any) : any
	if getActionParams ~= nil and util.advancedStationBuilderHooked == nil then
		util.advancedStationBuilderHooked = true
		util.getActionParams = function(definition : any, params : any, repository : any, isGamepadMode : any, refParams : any, ... : any) : any
			local ok, problem = pcall(function() : any
				local limits = ug_require(LIMITS) as {string : function(...: any) : any...}
				local kind = limits["kindOf"](definition) as string
				if kind ~= nil then
					local settings = type(definition) == "table" and (definition as table).params or nil
					if type(settings) == "table" then
						for __, setting in ipairs(settings as {table}) do
							if setting.key == "tracks" and type(setting.name) == "string" then
								tracksNames[setting.name as string] = true
							end
						end
					end
					limits["note"](kind, params, refParams)
				else
					limits["forget"]()
				end
				return nil
			end)
			report("noting the settings for the Station Tracks slider", ok, problem)
			return getActionParams(definition, params, repository, isGamepadMode, refParams, ...)
		end
	end

	-- The row of that slider: for a cargo station, the menu's function for a row hands the drawing over
	-- (advanced_station_builder_limits.script.tl): a slider over the numbers of tracks that fit, and the rest of
	-- the bar grayed. Every other row is the menu's own.
	local rowUtil = ug_require "::/gui/main/script_param_util.tl" as {string : any}
	local buildRow = rowUtil.buildScriptParamCompSimple as function(ScriptParamUtil.CompSimpleParam) : TreeNodeId
	local wrap = rowUtil.wrap as function(string, boolean, TreeNodeId, boolean, function(boolean), string) : TreeNodeId
	if buildRow == nil or wrap == nil or rowUtil.advancedStationBuilderHooked ~= nil then
		return
	end
	rowUtil.advancedStationBuilderHooked = true
	rowUtil.buildScriptParamCompSimple = function(param : ScriptParamUtil.CompSimpleParam) : TreeNodeId
		local ok, row = pcall(function() : TreeNodeId
			local scriptParam = param.scriptParam
			if scriptParam ~= nil and not param.compact and scriptParam.values ~= nil and tracksNames[scriptParam.name]
					and scriptParam.uiType == api.type["enum"].ScriptParamType.Slider then
				local limits = ug_require(LIMITS) as {string : function(...: any) : any...}
				local widest = limits["rowLimit"](#scriptParam.values) as integer
				if widest ~= nil then
					local rows = ug_require "advanced_station_builder::/gui/construction/advanced_station_builder_limits.script.tl" as {string : function(...: any) : any...}
					return rows["tracksRow"](param, widest, wrap) as TreeNodeId
				end
			end
			return nil
		end)
		report("the Station Tracks row", ok, row)
		if ok and row ~= nil then
			return row
		end
		return buildRow(param)
	end
end

local function hook(_replacementApi : ReactReplacementApi)
	local util = ug_require "::/gui/construction/construction_react_util.tl" as {string : any}
	local getDefinitions = util.getConstructionDefinitions as function() : {table}
	if getDefinitions == nil or util.advancedStationBuilderWaiting ~= nil then
		return
	end
	util.advancedStationBuilderWaiting = true
	local hooked = false
	util.getConstructionDefinitions = function() : {table}
		local definitions = getDefinitions()
		if not hooked then
			hooked = true
			local ok, problem = pcall(function() : any
				hookMenu(util)
				return nil
			end)
			report("setting up the Station Tracks slider", ok, problem)
		end
		return definitions
	end
end

return { hook = hook }
