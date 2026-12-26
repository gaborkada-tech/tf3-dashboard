-- Auto Signals for Transport Fever 3
-- Inspired by the TPF2 mod "AutoSig" (autosig2).
--
-- Adds an on/off switch and a distance slider to every rail signal tool. When a
-- signal is placed with the switch on, the game script auto_signals.script.lua
-- places more signals of the same type along the track.
--
-- TPF3 signals are edge object constructions (.con with an edgeObject block),
-- so the options are simply extra construction parameters. Their values end up
-- in the EDGE_OBJECT component of the built signal, where the game script
-- reads it. The GUI hook gui/construction/tools/auto_signals_tool.script.lua
-- makes the tool remember the chosen values (1.4).
--
-- The signals placed by the game script get no construction params: the
-- street proposal has no field for them, so the signal's update script sees
-- nil (or 0) for every param. Signal mods that choose their models by param
-- (e.g. "Pack de Signalisation SNCF") then return no models at all and the
-- game crashes (collision_util::CalcBoundingBox assertion, reported 2026-10-17).
-- So every signal we touch remembers its param defaults in its updateScript
-- params, and a loadScript wrapper fills empty params with them.

-- Keys and distance steps must match auto_signals/auto_signals.script.lua.
-- 1.2 replaced the old slider "auto_signals_distance" (with "Off" as first
-- value) by a switch + a slider under a new key.
local ENABLED_KEY = "auto_signals_enabled"
local SPACING_KEY = "auto_signals_spacing"
local REPLACE_KEY = "auto_signals_replace"
local DIRECTION_KEY = "auto_signals_direction"
local MIN_DISTANCE = 100
local MAX_DISTANCE = 2000
local STEP = 50

local DEFAULT_DISTANCE = 500

-- updateScript.params key with the defaults of the signal's own params.
local DEFAULTS_KEY = "auto_signals_defaults"
-- Not filled: our own options, and oneWay, which the engine sets itself.
local SKIP_DEFAULT = {
	[ENABLED_KEY] = true, [SPACING_KEY] = true, [REPLACE_KEY] = true, [DIRECTION_KEY] = true,
	oneWay = true,
}

local function makeValues()
	local values = {}
	for d = MIN_DISTANCE, MAX_DISTANCE, STEP do
		values[#values + 1] = string.format("%d m", d)
	end
	return values
end

local function isSignalConstruction(fileName, data)
	-- isEdgeObject = true without an edgeObject table: older form (ModWerkstatt bay_signale)
	if type(data) ~= "table" or (data.edgeObject == nil and data.isEdgeObject ~= true) then
		return false
	end
	local name = string.lower(tostring(fileName))
	-- waypoints, placeholders and airport signs (runway/taxiway) are not rail signals
	if string.find(name, "waypoint", 1, true) or string.find(name, "placeholder", 1, true)
		or string.find(name, "/air/", 1, true) or string.find(name, "runway", 1, true) or string.find(name, "taxi", 1, true) then
		return false
	end
	return string.find(name, "signal", 1, true) ~= nil
end

-- Signal params count from 1 and so does their defaultIndex (tested with our
-- own options, the SNCF signals rely on it too). Params shown only in some
-- years (yearFrom/yearTo) keep their range: some signals pick their model set
-- by which of them is present (ModWerkstatt bay_signale).
local function storeDefaults(data)
	if type(data.updateScript) ~= "table" or type(data.params) ~= "table" then
		return
	end
	local defaults = {}
	for _, p in ipairs(data.params) do
		if type(p) == "table" and type(p.key) == "string" and not SKIP_DEFAULT[p.key]
			and type(p.values) == "table" and #p.values > 0 then
			local idx = math.floor(tonumber(p.defaultIndex) or 1)
			defaults[p.key] = {
				value = math.max(1, math.min(idx, #p.values)),
				yearFrom = tonumber(p.yearFrom) or 0,
				yearTo = tonumber(p.yearTo) or 0,
			}
		end
	end
	if next(defaults) == nil then
		return
	end
	if data.updateScript.params == nil then
		data.updateScript.params = {}
	end
	if type(data.updateScript.params) == "table" then
		data.updateScript.params[DEFAULTS_KEY] = defaults
	end
end

local function isEmpty(v)
	v = tonumber(v)
	return v == nil or v < 1
end

local function inYear(d, year)
	if type(year) ~= "number" then
		return true
	end
	return (d.yearFrom == 0 or year >= d.yearFrom) and (d.yearTo == 0 or year < d.yearTo)
end

-- Signals placed by the game script arrive with all their params empty; only
-- then the defaults are filled in (into a copy). Signals placed by the player
-- always carry some of their params and are passed through unchanged.
local function fillDefaults(params, defaults)
	if type(params) == "table" then
		for key in pairs(defaults) do
			if not isEmpty(params[key]) then
				return params
			end
		end
	end
	local out = {}
	if type(params) == "table" then
		for k, v in pairs(params) do
			out[k] = v
		end
	end
	local year = type(params) == "table" and tonumber(params.year) or nil
	for key, d in pairs(defaults) do
		if type(d) == "table" and inYear(d, year) then
			out[key] = d.value
		end
	end
	return out
end

local wrapped = setmetatable({}, { __mode = "k" })

local function addParam(fileName, data)
	data.params = data.params or {}
	for _, p in ipairs(data.params) do
		if p.key == ENABLED_KEY then
			return
		end
	end
	local function add(param)
		param.yearFrom = 0
		param.yearTo = 0
		data.params[#data.params + 1] = param
	end
	add({
		key = ENABLED_KEY,
		name = _("auto_signals_enabled_name"),
		tooltip = _("auto_signals_enabled_tooltip"),
		values = { _("auto_signals_off"), _("auto_signals_on") },
		displayMode = "Horizontal",
		defaultIndex = 1,
		uiType = "Button",
	})
	add({
		key = SPACING_KEY,
		name = _("auto_signals_spacing_name"),
		tooltip = _("auto_signals_spacing_tooltip"),
		values = makeValues(),
		-- same counting as the buttons (defaultIndex = 1 shows the first value)
		defaultIndex = math.floor((DEFAULT_DISTANCE - MIN_DISTANCE) / STEP) + 1,
		uiType = "Slider",
	})
	add({
		key = REPLACE_KEY,
		name = _("auto_signals_replace_name"),
		tooltip = _("auto_signals_replace_tooltip"),
		values = { _("auto_signals_no"), _("auto_signals_yes") },
		displayMode = "Horizontal",
		defaultIndex = 1,
		uiType = "Button",
	})
	add({
		key = DIRECTION_KEY,
		name = _("auto_signals_direction_name"),
		tooltip = _("auto_signals_direction_tooltip"),
		values = { _("auto_signals_forward"), _("auto_signals_backward") },
		displayMode = "Horizontal",
		defaultIndex = 1,
		uiType = "Button",
	})
	debugPrint("[auto_signals] added options to " .. tostring(fileName))
end

function data()
return {
	runFn = function (captureParams, settings, allModParams)
		addModifier("loadConstruction", function (fileName, data)
			if isSignalConstruction(fileName, data) then
				local ok, err = pcall(storeDefaults, data)
				if ok then
					ok, err = pcall(addParam, fileName, data)
				end
				if not ok then
					debugPrint("[auto_signals] " .. tostring(fileName) .. ": " .. tostring(err))
				end
			end
			return data
		end)

		-- Fill empty params of the signals marked by storeDefaults before their
		-- update script runs; other scripts are passed through unchanged.
		addModifier("loadScript", function (fileName, data)
			if type(data) ~= "table" or type(data.updateFn) ~= "function" or wrapped[data] then
				return data
			end
			local updateFn = data.updateFn
			data.updateFn = function (captureParams, params, ...)
				local defaults = type(captureParams) == "table" and captureParams[DEFAULTS_KEY] or nil
				if type(defaults) == "table" then
					local ok, filled = pcall(fillDefaults, params, defaults)
					if ok then
						params = filled
					end
				end
				return updateFn(captureParams, params, ...)
			end
			wrapped[data] = true
			return data
		end)
	end
}
end
