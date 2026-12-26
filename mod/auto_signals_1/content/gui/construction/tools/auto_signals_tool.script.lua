-- Auto Signals: remember the tool options (GUI side).
--
-- The four options are construction params of every rail signal (added by
-- content/mod.script.lua). The construction menu shows a param's stored value
-- or, without one, its defaultIndex; users saw the options jump back to the
-- defaults (500 m) when they came back to the signal tool (mod.io 2026-11).
--
-- Registered as a "construction_tool" (official extension point of the
-- construction menu), getDefinition returns nil = no menu entry of our own.
-- Loading this file patches the vanilla module
-- gui/construction/construction_react_util.tl (same way as parallel_tracks):
--   getConstructionDefinitions: our params of every signal definition
--     - start at the remembered value (defaultIndex),
--     - keep one value for all categories (preserveValueInAllCategories),
--     - remember every change (onChangeFn) and write it into the defaultIndex
--       of the same option of all other signals.
--   getActionParams: does the same for definitions built before the patch.
-- The values are kept until the game is closed. Saving them with
-- app.saveUserdata does not work for mods: app.loadUserdata("mod_settings", ...)
-- failed in game with "The directory you trying to access is not available or
-- invalid" (tested 2026-11-15), so 1.4 does not try it.

-- Must match content/mod.script.lua.
local KEYS = { "auto_signals_enabled", "auto_signals_spacing", "auto_signals_replace", "auto_signals_direction" }
local ENABLED_KEY = KEYS[1]

local function log(msg)
	debugPrint("[auto_signals] " .. tostring(msg))
end

local isOurKey = {}
for _, k in ipairs(KEYS) do isOurKey[k] = true end

-- key -> 1-based value index chosen last
local remembered = {}
-- key -> set of patched menu param tables (weak: definitions may be rebuilt)
local patchedByKey = {}
for _, k in ipairs(KEYS) do patchedByKey[k] = setmetatable({}, { __mode = "k" }) end
local patched = setmetatable({}, { __mode = "k" })

local function toIndex(v)
	v = tonumber(v)
	if v == nil or v ~= v then return nil end
	v = math.floor(v + 0.5)
	if v < 1 then return nil end
	return v
end

local function clampFor(param, v)
	local n = type(param.values) == "table" and #param.values or 0
	if n < 1 then return v end
	return math.max(1, math.min(v, n))
end

-- menu params ----------------------------------------------------------------

local function remember(key, value)
	local v = toIndex(value)
	if v == nil or not isOurKey[key] then return end
	remembered[key] = v
	for p in pairs(patchedByKey[key]) do
		p.defaultIndex = clampFor(p, v)
	end
end

local function patchParam(p)
	if patched[p] then return false end
	patched[p] = true
	local key = p.key
	p.preserveValueInAllCategories = true
	p.resetOnCategoryChange = false
	p.resetOnDefinitionChange = false
	p.resetOnMenuClose = false
	if remembered[key] then
		p.defaultIndex = clampFor(p, remembered[key])
	end
	local orig = p.onChangeFn
	p.onChangeFn = function(newValue, paramsApi, oldValue)
		local ok, err = pcall(remember, key, newValue)
		if not ok then log("remember error: " .. tostring(err)) end
		if orig then return orig(newValue, paramsApi, oldValue) end
	end
	patchedByKey[key][p] = true
	return true
end

-- Patches our params of a signal definition; true if something was new.
local function patchDefinition(def)
	if type(def) ~= "table" or type(def.params) ~= "table" then return false end
	local isSignal = false
	for _, p in ipairs(def.params) do
		if type(p) == "table" and p.key == ENABLED_KEY then isSignal = true break end
	end
	if not isSignal then return false end
	local any = false
	for _, p in ipairs(def.params) do
		if type(p) == "table" and isOurKey[p.key] and patchParam(p) then any = true end
	end
	return any
end

local function patch()
	local ok, mod = pcall(ug_require, "::/gui/construction/construction_react_util.tl")
	if not ok or type(mod) ~= "table" then
		log("could not load construction_react_util: " .. tostring(mod))
		return
	end
	if mod.__autoSignalsPatched then return end
	mod.__autoSignalsPatched = true

	local origGetConstructionDefinitions = mod.getConstructionDefinitions
	mod.getConstructionDefinitions = function(...)
		local defs = origGetConstructionDefinitions(...)
		local ok2, err = pcall(function()
			local n = 0
			for _, def in ipairs(defs or {}) do
				if patchDefinition(def) then n = n + 1 end
			end
			log("remembering options of " .. n .. " signal definitions")
		end)
		if not ok2 then log("definitions error: " .. tostring(err)) end
		return defs
	end

	-- Normally unused: the first vanilla call of forEachDefinition (game.tl,
	-- getAllCompanyDefinitions at GUI start) loads this file, the construction
	-- menu fetches its definitions later through the wrapper above. If a signal
	-- definition still shows up here unpatched, vanilla has already taken the
	-- current values (setActiveDefinition) from the old defaults, while the
	-- window would now show the remembered ones. So the values are synced: the
	-- params of this call are corrected and the menu's own changeParam updates
	-- its current values (Codex review 2026-11-15).
	local origGetActionParams = mod.getActionParams
	mod.getActionParams = function(definition, params, repository, isGamepad, refParams, ...)
		local ok2, err = pcall(function()
			if not patchDefinition(definition) then return end
			log("remembering options late for " .. tostring(definition.resName))
			local menuApi = refParams and refParams:get() and refParams:get():getApi()
			local fixed = {}
			if type(params) == "table" then
				for k, v in pairs(params) do fixed[k] = v end
			end
			local changed = {}
			for _, p in ipairs(definition.params) do
				if patched[p] and remembered[p.key] then
					local want = clampFor(p, remembered[p.key])
					if fixed[p.key] ~= nil and fixed[p.key] ~= want then
						fixed[p.key] = want
						changed[#changed + 1] = p
					end
				end
			end
			if #changed == 0 then return end
			params = fixed
			for _, p in ipairs(changed) do
				local info = menuApi and menuApi.getParamByKey(p.key)
				if info and info.param == p then
					menuApi.changeParam(info.index, fixed[p.key])
				else
					log("late sync without menu api for " .. tostring(p.key))
				end
			end
		end)
		if not ok2 then log("action params error: " .. tostring(err)) end
		return origGetActionParams(definition, params, repository, isGamepad, refParams, ...)
	end
	log("gui hook loaded")
end

local ok, err = pcall(patch)
if not ok then log("gui hook failed: " .. tostring(err)) end

local M = {
	getDefinition = function(resName, repository, params)
		return nil -- no menu entry of our own
	end,
}

function data()
	return M
end

return M
