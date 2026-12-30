-- How many station tracks the Station Tracks slider offers. The station's grid has 25 rows: a cargo station with
-- many tracks does not fit with buildings on both sides or passthrough tracks inside it. The settings panel cannot
-- leave single values of a slider out, so the slider is moved to the most tracks that fit whenever the other
-- settings rule out the number it shows, and its row is drawn with a slider over the numbers that fit and a grayed
-- piece of the bar for the rest (the way Advanced Track Patterns does it for its Radius slider).
-- gui/construction/advanced_station_builder_hook.script.tl tells this file the settings each time the menu takes
-- them over (note); gui/construction/advanced_station_builder_limits.script.tl lets it move the slider (step) and
-- draws the row. It also keeps whether the entry in use is one of this mod's (ownEntry), for that plugin to leave
-- construction mode after a build.
local limits = { }

local LAYOUT = "advanced_station_builder::/stations/advanced_station_builder/layout.lua"

-- how many steps of the menus the slider is left alone after the last change of a setting, so that it is put
-- back once when the mouse rests instead of against every move of a drag
local REST = 12
-- how many times in a row the slider is put back before giving up (should the panel ever not take the value, it is
-- not tried again forever)
local MAX_PUT_BACKS = 3

-- what the menu showed last: the most tracks that fit (nil: all of them), how many positions the slider has,
-- whether this entry is ever limited, and the slider that is waiting to be put back
local shown = { widest = nil, count = nil, pending = nil, ruled = false }
-- the kind of station of the entry of this mod in use, nil when the entry in use is another or the menu is shut
local entry = nil
-- whether the menu has told this file of an entry at all (the hook of advanced_station_builder_hook.script.tl works)
local heard = false
-- how many times in a row the slider has been put back without the settings coming back within the limit
local putBacks = 0

-- The kind of station of a menu definition of this mod, nil for every other entry.
function limits.kindOf(definition)
	if type(definition) ~= "table" or type(definition.resName) ~= "string" then
		return nil
	end
	for _, kind in ipairs({ "cargo", "passenger" }) do
		if string.find(definition.resName, "advanced_station_builder/" .. kind .. "_station", 1, true) then
			return kind
		end
		if string.find(definition.resName, "advanced_station_builder/" .. kind .. "_terminus", 1, true) then
			return kind .. "_terminus"
		end
	end
	return nil
end

-- Called with the settings each time the menu takes them over. panel: the menu's reference to its settings panel.
function limits.note(kind, params, panel)
	entry = kind
	heard = true
	local layout = require(LAYOUT)
	if type(params) ~= "table" then
		return
	end
	local count = layout.MAX_TRACKS[kind]
	local widest = layout.widestTracks(kind, params)
	-- (a passenger station of every number of tracks fits: its slider stays the game's own)
	shown.ruled = kind == "cargo" or kind == "cargo_terminus"
	shown.count = count
	shown.widest = widest < count and widest or nil
	local now = tonumber(params.tracks)
	shown.pending = (now ~= nil and math.floor(now) > widest) and { wanted = widest, panel = panel, steps = 0 } or nil
	if shown.pending == nil then
		putBacks = 0
	end
end

-- For the row of a slider with `count` positions: when this is the Station Tracks slider of an entry the other
-- settings can limit, the most tracks those set now allow (`count` when they allow all); nil otherwise. The row is
-- drawn by the mod for such an entry whether or not it is limited at the moment, so that it can follow a change of
-- the other settings at once.
function limits.rowLimit(count)
	if shown.ruled and count == shown.count then
		return shown.widest or count
	end
	return nil
end

-- Called when the menu takes over the settings of another entry.
function limits.forget()
	shown.widest, shown.count, shown.pending, shown.ruled = nil, nil, nil, false
	entry = nil
	heard = true
	putBacks = 0
end

-- Called when the construction menu is shut: no entry is in use until the menu takes over settings again.
function limits.shut()
	entry = nil
end

-- Whether the entry in use is one of this mod's (the menus leave construction mode after it has built a station).
-- Should the menu never tell this file of its entries (its hook not working in some version of the game), every
-- build of a station of this mod counts as one from its own entry, so that construction mode is still left.
function limits.ownEntry()
	return entry ~= nil or not heard
end

-- Called with every step of the menus: puts the slider back once it has rested. react: the game's react module.
function limits.step(react)
	local pending = shown.pending
	if pending == nil then
		return
	end
	pending.steps = pending.steps + 1
	if pending.steps >= REST then
		shown.pending = nil
		if putBacks < MAX_PUT_BACKS and limits.show(pending.panel, pending.wanted, react) then
			putBacks = putBacks + 1
		end
	end
end

-- Moves the Station Tracks slider of the settings panel to `wanted`, the way a click on it does. Does nothing when
-- the panel is not there or already shows the value.
function limits.show(panel, wanted, react)
	if panel == nil or panel:hasExpired() then
		return false
	end
	local node = panel:get()
	if node == nil or node:getIdentity() == nil then
		return false
	end
	local panelApi = node:getApi()
	if panelApi == nil then
		return false
	end
	local info = panelApi.getParamByKey("tracks")
	if info == nil or info.value == wanted then
		return false
	end
	panelApi.changeParam(info.index, wanted)
	-- a change through the panel opens the popover of the setting again: keep it shut
	react.fireEvent(nil, "constructionSetSuppressCallout", true)
	return true
end

return limits
