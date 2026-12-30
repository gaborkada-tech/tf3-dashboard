--[[
  Road&Rail Station Expander - side window for train stations.

  An invisible element in the bottom game bar is always mounted (game bar
  plugin). While the construction menu is open and one of the game's train
  station items is chosen, it shows our own small window next to the menu:
    Expander  On / Off   (Off: the station is built exactly as the game or
                          another station mod builds it)
    Main Building        Auto / Small / Medium / Large
    Main Building Position  Left / Centre / Right (through stations only)
    Platform N: Type     cargo stations, one row per cargo platform
  The settings are read by the GUI hook (road_station_expander_reset.script,
  getActionParams), which builds the station through our hidden template.
  Both files share one table in the construction_react_util module (__rse).
  After a change the construction tool is asked to render again (the game's
  own "preferredLayerConfig" event with the config it already had), so the
  preview follows at once.
]]

local react = ug_require "::/gui/main/react.lua"
local builtin = ug_require "::/gui/main/builtin.lua"
local game_react_globals = ug_require "::/gui/main/game_react_globals.tl"

local DEBUG = false
local WINDOW_ID = "road_station_expander.window"
local WIN_X, WIN_Y = 0.005, 0.30
local MAX_PLATFORMS = 5

local H = builtin.type.Orientation.Horizontal
local V = builtin.type.Orientation.Vertical

local function log(msg)
	if DEBUG then print("[road_station_expander] " .. msg) end
end

local function tr(text)
	if type(_) == "function" then return _(text) end
	return text
end

local function numbered(key, n)
	return (string.gsub(tr(key), "{n}", tostring(n)))
end

-- shared with the GUI hook (same table, see the header)
local function shared()
	local ok, util = pcall(ug_require, "::/gui/construction/construction_react_util.tl")
	if not ok or type(util) ~= "table" then return nil end
	if type(util.__rse) ~= "table" then
		util.__rse = { S = { on = true, building = 1, pos = 1, rspec = { 1, 1, 1, 1, 1 } }, rail = nil, railSeq = 0 }
	end
	return util.__rse
end

local function cargoPlatforms(tracks)
	local n = 1 + math.floor((tracks or 1) / 2)
	if n > MAX_PLATFORMS then n = MAX_PLATFORMS end
	return n
end

---------------------------------------------------------------------------------------------------
-- preview: let the construction tool render again

local pref = { config = nil }   -- the layer config the game currently prefers
local sending = false
local pendingNil = false
local busy = 0
local queued = false

local function doRerender()
	local ok, err = pcall(function()
		sending = true
		if pref.config ~= nil then
			-- a copy is a new object: the tool's state changes and it renders again
			react.fireEvent(nil, "preferredLayerConfig", { config = api.type.LayerConfig.new(pref.config) })
			busy = 3
		else
			-- no preferred layer: an empty one now and nil again on the next frame
			react.fireEvent(nil, "preferredLayerConfig", { config = api.type.LayerConfig.new() })
			pendingNil = true
			busy = 4
		end
		sending = false
	end)
	sending = false
	if not ok then log("preview refresh failed: " .. tostring(err)) end
end

local function rerender()
	if busy > 0 then queued = true return end
	doRerender()
end

local function stepRerender()
	if pendingNil then
		pendingNil = false
		sending = true
		pcall(function() react.fireEvent(nil, "preferredLayerConfig", { config = nil }) end)
		sending = false
	end
	if busy > 0 then
		busy = busy - 1
		return
	end
	if queued then
		queued = false
		doRerender()
	end
end

---------------------------------------------------------------------------------------------------
-- window

-- one setting like the game's construction settings (Sparse display): the name on its
-- own line, below it small buttons centred in a row that wraps (CSS: road_station_expander.css)
local function choice(label, items, selected, onPick, tip, tips)
	local buttons = {}
	for i, it in ipairs(items) do
		local t = tips and tips[i] or tip
		buttons[i] = { content = builtin.TextView{ meta = { class = "font-scale-body" }, text = it }, meta = t and { tooltip = t } or nil }
	end
	return builtin.Component{
		meta = { class = "rse-param", tooltip = tip },
		layout = builtin.BoxLayout{
			orientation = V,
			children = {
				builtin.TextView{ meta = { class = "rse-param-label, font-scale-body" }, text = label },
				builtin.ToggleButtonGroup{ layout = "Flow", buttons = buttons, selected = selected, deselectAllowed = false,
					onValueChange = function(i) onPick(i) end },
			},
		},
	}
end

-- thin line between groups, the game's own separator image
local function separator()
	return builtin.ImageView{ meta = { class = "rse-separator" }, path = "::/gui/entity_window/design/window_card_heading_decor.tga" }
end

-- position buttons are shown Left, Centre, Right; the values stay 1 = Centre, 2 = Left, 3 = Right
local POS_SHOWN = { 2, 1, 3 }
local function posIndex(value)
	for i, v in ipairs(POS_SHOWN) do if v == value then return i end end
	return 2
end

-- a built station is edited (station editor): which era's modules the list offers
local function editItems(params)
	local edit = params.edit
	local items = {
		choice(tr("RSE_ERA_EDIT_NAME"), { tr("RSE_BUILDING_AUTO"), "1900", "1950", "1990" }, edit.selected,
			params.setStationEra, tr("RSE_ERA_EDIT_TT")),
	}
	if edit.kind == "road" then
		-- bus/tram and truck stations: platforms, paths and entrances all follow the
		-- station's year, so their era can only change for the whole station
		items[#items + 1] = separator()
		items[#items + 1] = choice(tr("RSE_ERA_STATION_NAME"), { tr("RSE_BUILDING_AUTO"), "1900", "1950", "1990" },
			edit.stationEra, params.setRoadStationEra, tr("RSE_ERA_STATION_TT"))
	end
	return items
end

local function panelItems(params)
	if params.edit then
		return editItems(params)
	end
	local S = params.S
	local rail = params.rail or {}
	local items = {
		choice(tr("RSE_WIN_EXPANDER"), { tr("RSE_ON"), tr("RSE_OFF") }, S.on and 1 or 2, params.setOn,
			tr("RSE_WIN_EXPANDER_TT")),
	}
	if S.on then
		items[#items + 1] = separator()
		items[#items + 1] = choice(tr("RSE_ERA_NAME"), { tr("RSE_BUILDING_AUTO"), "1900", "1950", "1990" },
			S.era or 1, params.setEra, tr("RSE_ERA_TOOLTIP"))
		items[#items + 1] = choice(tr("RSE_LEN_NAME"), { tr("RSE_LEN_MENU"), "400 m", "480 m", "560 m", "640 m", "720 m", "840 m" },
			S.length or 1, params.setLength, tr("RSE_LEN_TOOLTIP"))
		items[#items + 1] = choice(tr("RSE_BUILDING_NAME"),
			{ tr("RSE_BUILDING_AUTO"), tr("RSE_BUILDING_SMALL"), tr("RSE_BUILDING_MEDIUM"), tr("RSE_BUILDING_LARGE") },
			S.building or 1, params.setBuilding, tr("RSE_BUILDING_TOOLTIP"),
			{ tr("RSE_BUILDING_AUTO_TT"), tr("RSE_BUILDING_SMALL_TT"), tr("RSE_BUILDING_MEDIUM_TT"), tr("RSE_BUILDING_LARGE_TT") })
		if not rail.head then
			items[#items + 1] = choice(tr("RSE_BPOS_NAME"), { tr("RSE_SIDE_LEFT"), tr("RSE_BPOS_CENTER"), tr("RSE_SIDE_RIGHT") },
				posIndex(S.pos or 1), params.setPos, tr("RSE_BPOS_TOOLTIP"))
		end
		if rail.cargo then
			-- like the truck stations: choose a platform, then its type (All = no own types shown)
			local n = cargoPlatforms(rail.tracks)
			local edit = S.edit or 0
			if edit > n then edit = 0 end
			local values = { tr("RSE_EDIT_ALL") }
			for p = 1, n do values[#values + 1] = tostring(p) end
			items[#items + 1] = separator()
			items[#items + 1] = choice(tr("RSE_EDIT_NAME"), values, edit + 1, params.setEdit, tr("RSE_REDIT_TOOLTIP"))
			if edit >= 1 then
				items[#items + 1] = choice(numbered("RSE_RSPEC_NAME", edit),
					{ tr("RSE_DEFAULT"), tr("Universal"), tr("Liquid"), tr("Bulk"), tr("Flatbed"), tr("Goods") },
					(S.rspec and S.rspec[edit]) or 1, function(i) params.setSpec(edit, i) end, tr("RSE_PSPEC_TOOLTIP"))
			end
		end
	end
	return items
end

-- Controller (gamepad mode): the window only shows the settings until the player
-- enters it with the tool's "Station Expander" button (added in
-- road_station_expander_reset.script); then the D-pad moves between the buttons
-- and Back gives the controls back to the construction menu, like the game's own
-- settings panel. With mouse and keyboard nothing of this is used.
-- the tools that can carry our button: their hint shows only while that tool is active
local PAD_SOURCES = { "action.constructionbuilder", "action.streetterminalbuilder.terminal", "action.modulebuilder" }

-- the button glyph like the game's own "LB + Y" hint above its settings window
-- (builtin.KeybindingHintDisplay draws the button of the player's controller):
-- overflow children of a FloatingLayout, placed above the window's top left corner
-- by the CSS (class rse-keyhint), as the game does in ConstructionParamsWindow
local function keyHintChildren(hints)
	local children = {}
	for _, h in ipairs(hints) do
		children[#children + 1] = builtin.FloatingLayoutChild{
			overflowMode = builtin.type.FloatingLayoutOverflowMode.Overflow,
			item = builtin.KeybindingHintDisplay{ meta = { class = "overflow-mode, rse-keyhint" },
				inputAction = h.action, sourceId = h.sourceId, source = h.source },
		}
	end
	return children
end

local Panel = react.RegisterRecipe("RoadStationExpanderPanel", function(params)
	local items = panelItems(params)
	local pad = params.pad == true
	local padFocus = pad and params.padFocus == true
	local hintChildren = nil
	if pad then
		local refSelf = react.useSelfRef()
		local padAction = params.padAction or "IA_OPTION1"
		local hints = {}
		if padFocus then
			hints[1] = { action = "IA_CLOSE_TOPMOST_WINDOW", source = refSelf }
		else
			for i, id in ipairs(PAD_SOURCES) do hints[i] = { action = padAction, sourceId = id } end
		end
		hintChildren = keyHintChildren(hints)
		-- not focusable until entered: the window can never keep the controls
		react.setDisableFocusable(not padFocus)
		if padFocus then
			react.useInputAction("IA_NAV_LEFT", react.iaFocusTraversal(true, false))
			react.useInputAction("IA_NAV_RIGHT", react.iaFocusTraversal(true, true))
			react.useInputAction("IA_NAV_UP", react.iaFocusTraversal(false, false))
			react.useInputAction("IA_NAV_DOWN", react.iaFocusTraversal(false, true))
			local back = react.iaHandler(function() params.leavePad("back") end)
			react.useInputAction("IA_CLOSE_TOPMOST_WINDOW", back)
			react.useInputAction("IA_MENU_BACK", react.iaHandler(function() params.leavePad("menu back") end))
			-- the same button leaves too, but not from the press that just entered
			react.useInputAction(padAction, react.iaHandler(function()
				if params.justEntered() then return end
				params.leavePad("button")
			end))
		end
		react.onStep(function()
			if padFocus and params.takeFocus() then
				local ok, err = pcall(function()
					refSelf:get():focus()
					local wc = game_react_globals.getDefaultWindowApi()
					if wc and wc.moveSingletonWindowToFront then wc.moveSingletonWindowToFront(params.windowRecipe()) end
				end)
				log("controller: focus " .. (ok and "taken" or ("failed " .. tostring(err))))
			end
		end)
	end
	local body = builtin.Component{
		meta = { class = "rse-window-content", disableFocusableRecursive = pad and not padFocus or nil },
		layout = builtin.BoxLayout{ orientation = V, children = items },
	}
	if hintChildren then
		local children = { builtin.FloatingLayoutChild{ item = body } }
		for _, c in ipairs(hintChildren) do children[#children + 1] = c end
		body = builtin.FloatingLayout{ children = children }
	end
	-- a recipe must return a layout (a Component here crashed: "Recipe child must be a layout")
	return builtin.BoxLayout{ orientation = V, children = { body } }
end)

local WINDOW_OPTIONS = {
	{ "closable", false },
	{ "autoFocusOnBecomingVisible", false },
	{ "autoVisibilityOnFocusChange", false },
	{ "initialX", WIN_X },
	{ "initialY", WIN_Y },
	{ "id", WINDOW_ID },
}

-- Can this field be set on the game's Window parameters? Tested once per field on
-- a fresh parameter object; when the test itself is not possible, the field is used.
local fieldOk = {}
local function windowFieldOk(name, value)
	if fieldOk[name] == nil then
		local cls = nil
		pcall(function() cls = api.gui.react.params.builtin.Window end)
		if cls == nil or type(cls.new) ~= "function" then
			fieldOk[name] = true
		else
			fieldOk[name] = pcall(function()
				local u = cls.new()
				u[name] = value
			end)
			if not fieldOk[name] then print("[road_station_expander] window field not available in this game version: " .. name) end
		end
	end
	return fieldOk[name]
end

local Window = react.RegisterWrapperRecipe("RoadStationExpanderWindow", builtin.Window, function(params)
	local p = {
		meta = { class = "rse-window" },
		title = "Road&Rail Station Expander",
		content = Panel(params),
	}
	-- optional fields only where this game version knows them (the PS5 version's
	-- Window has no "closable": "Could not assign value to userdata 'closable'")
	for _, f in ipairs(WINDOW_OPTIONS) do
		if windowFieldOk(f[1], f[2]) then p[f[1]] = f[2] end
	end
	return builtin.Window(p)
end)

---------------------------------------------------------------------------------------------------
-- watcher: always mounted (empty element in the game bar)

local W = { open = false, step = 0, lastIds = "", seq = -1, pad = false, padSeq = 0 }

local function isGamepadMode()
	local pad = false
	pcall(function() pad = api.util.getInputMode() == api.type["enum"].InputMode.Gamepad end)
	return pad
end
W.recipe = Window

local sendStationEra, sendRoadStationEra   -- station editor: defined with the editor code below

local function windowParams()
	local R = shared()
	local S = R and R.S or {}
	local function changed(what)
		log("window: " .. what)
		W.update()
		rerender()
	end
	local padState = R and R.pad or {}
	return {
		pad = W.pad,
		padFocus = padState.focus == true,
		padAction = padState.action,
		justEntered = function()
			return padState.enteredAt ~= nil and os.clock() - padState.enteredAt < 0.6
		end,
		takeFocus = function()
			if padState.want then padState.want = false; return true end
			return false
		end,
		leavePad = function(why)
			padState.focus = false
			padState.want = false
			log("controller: leave side window (" .. tostring(why) .. ")")
			W.update()
			-- the construction menu takes the controls again (the game's own event)
			pcall(function() react.fireEvent(nil, "constructionMenuResetFocusMode") end)
		end,
		windowRecipe = function() return W.recipe end,
		S = S,
		rail = R and R.rail or nil,
		edit = W.edit,
		setStationEra = function(i) sendStationEra(W.edit, i) end,
		setRoadStationEra = function(i) sendRoadStationEra(W.edit, i) end,
		setOn = function(i)
			S.on = i == 1
			changed("Expander " .. (S.on and "On" or "Off"))
		end,
		setLength = function(i)
			S.length = i
			changed("length " .. i)
		end,

		setEra = function(i)
			S.era = i
			changed("era " .. i)
		end,
		setBuilding = function(i)
			S.building = i
			changed("main building " .. i)
		end,
		setPos = function(i)
			S.pos = POS_SHOWN[i] or 1
			changed("position " .. S.pos)
		end,
		setEdit = function(i)
			S.edit = i - 1
			log("window: edited platform " .. S.edit)
			W.update()   -- only the rows change, the station stays the same
		end,
		setSpec = function(p, i)
			S.rspec = S.rspec or { 1, 1, 1, 1, 1 }
			S.rspec[p] = i
			changed("platform " .. p .. " type " .. i)
		end,
	}
end

function W.update()
	local wc = game_react_globals.getDefaultWindowApi()
	if wc and W.open then wc.addSingletonWindow(Window, windowParams()) end
end

local function openWindow()
	W.open = true
	W.update()
	log("window opened")
end

local function closeWindow()
	if not W.open then return end
	W.open = false
	local R = shared()
	if R and R.pad then R.pad.focus = false; R.pad.want = false end
	local wc = game_react_globals.getDefaultWindowApi()
	if wc then wc.removeAllWindows(Window) end
	log("window closed")
end

---------------------------------------------------------------------------------------------------
-- station editor: show the modules of the edited station's era
--   train station: rse_year (stored by our template) or the era of most of its modules
--   road station: rse_era (Building Era setting)
-- Only when that era differs from the current one; otherwise the game's own list.

local ERA_YEAR = { a = 1920, b = 1970, c = 2000 }
local ROAD_ERA_YEAR = { [2] = 1920, [3] = 1970, [4] = 2000 }
local function eraOf(year)
	return year >= 1990 and "c" or year >= 1950 and "b" or "a"
end

local E = { entity = nil, applied = nil, listEra = {} }   -- listEra: per station, chosen in the window (this session)

local function stationYear(entity)
	local c = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
	if not c then return nil end
	local file = tostring(c.fileName)
	local p = c.params
	if file:find("stations/rail/modular_station/modular_station.con", 1, true) then
		if type(p.rse_year) == "number" and p.rse_year > 0 then return p.rse_year, "stored" end
		local count = { a = 0, b = 0, c = 0 }
		if type(p.modules) == "table" or type(p.modules) == "userdata" then
			for _, m in pairs(p.modules) do
				local name = type(m) == "table" and m.name or (type(m) ~= "string" and m and m.name) or m
				local e = type(name) == "string" and name:match("_era_([abc])[_%.]")
				if e then count[e] = count[e] + 1 end
			end
		end
		local best, n = nil, 0
		for e, k in pairs(count) do if k > n then best, n = e, k end end
		if best then return ERA_YEAR[best], "modules " .. count.a .. "/" .. count.b .. "/" .. count.c end
	elseif file:find("stations/street/modular_street_station/", 1, true) then
		local y = ROAD_ERA_YEAR[p.rse_era or 1]
		if y then return y, "Building Era" end
	end
	return nil
end

local function applyEditorYear(R, year)
	local key = year and tostring(year) or "game"
	if E.applied == key then return end
	E.applied = key
	local shown = 0
	for _, m in ipairs(R.eraModules or {}) do
		if year == nil then
			m.av.yearFrom = m.from
			m.av.yearTo = m.to
		else
			local available = (m.from == 0 or m.from <= year) and (m.to == 0 or m.to > year)
			m.av.yearFrom = available and 0 or 99999
			m.av.yearTo = 0
			if available then shown = shown + 1 end
		end
	end
	log("station editor modules: " .. (year and ("year " .. year .. ", " .. shown .. " of " .. #(R.eraModules or {})) or "game"))
end

local function stepEditor(R, ids)
	local editing = ids[1] == "Construction" and (ids[2] == "variant-modules" or ids[2] == "variant-module-bulldozer")
	local year = nil
	if editing and E.entity and E.listEra[E.entity] then
		-- chosen in the window: the list offers that era (the station is not changed)
		year = E.listEra[E.entity]
		local current = 2000
		pcall(function() current = api.engine.util.getYear() end)
		if eraOf(year) == eraOf(current) then year = nil end
	elseif editing and E.entity then
		local ok, y, why = pcall(stationYear, E.entity)
		if ok and y then
			local current = 2000
			pcall(function() current = api.engine.util.getYear() end)
			if eraOf(y) ~= eraOf(current) then
				year = y
				if E.loggedEntity ~= E.entity then
					E.loggedEntity = E.entity
					log("edited station " .. tostring(E.entity) .. ": era year " .. y .. " (" .. tostring(why) .. ")")
				end
			end
		elseif not ok then
			log("station era failed: " .. tostring(y))
		end
	end
	applyEditorYear(R, year)
end

-- The station being edited (for the window): one of ours and the list era chosen for it
local LIST_ERA_YEAR = { [2] = 1920, [3] = 1970, [4] = 2000 }
local function editInfo(ids)
	local editing = ids[1] == "Construction" and (ids[2] == "variant-modules" or ids[2] == "variant-module-bulldozer")
	if not editing or not E.entity then return nil end
	local c = api.engine.getComponent(E.entity, api.type.ComponentType.CONSTRUCTION)
	if not c then return nil end
	local file = tostring(c.fileName)
	local kind = file:find("stations/rail/modular_station/modular_station.con", 1, true) and "rail"
		or file:find("stations/street/modular_street_station/", 1, true) and "road" or nil
	if not kind then return nil end
	local sel = 1
	local y = E.listEra[E.entity]
	for i, v in pairs(LIST_ERA_YEAR) do if v == y then sel = i end end
	local stationEra = 1
	if kind == "road" then
		stationEra = c.params.rse_era or 1
		if stationEra < 1 or stationEra > 4 then stationEra = 1 end
	end
	return { kind = kind, entity = E.entity, selected = sel, stationEra = stationEra,
		key = kind .. E.entity .. sel .. "_" .. stationEra }
end

-- Bus/tram and truck station: the whole station is rebuilt with the chosen era
-- (rse_era, used by the era wrapper in mod.script); usual costs.
sendRoadStationEra = function(edit, i)
	if not edit or edit.kind ~= "road" then return end
	local ok, err = pcall(function()
		local c = api.engine.getComponent(edit.entity, api.type.ComponentType.CONSTRUCTION)
		if not c then return end
		local params = c.params
		params.rse_era = i
		local proposal = api.engine.util.proposal.createProposalReplaceConstruction(edit.entity, params)
		if not proposal then log("road station era: no proposal") return end
		api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, nil, false, true), function(res, success)
			log("road station era " .. i .. " sent for station " .. tostring(edit.entity) .. ": " .. tostring(success))
		end)
	end)
	if not ok then log("road station era failed: " .. tostring(err)) end
end

-- Only the module list changes; the built station stays as it is.
sendStationEra = function(edit, i)
	if not edit then return end
	E.listEra[edit.entity] = LIST_ERA_YEAR[i]
	log("module list era for station " .. tostring(edit.entity) .. ": " .. tostring(LIST_ERA_YEAR[i] or "Auto"))
	W.update()
end

local function step()
	stepRerender()
	W.step = W.step + 1
	if W.step % 5 ~= 0 then return end
	local ids = {}
	pcall(function() ids = api.gui.contextHelper.getIdsOfActiveTool() or {} end)
	local key = table.concat(ids, ",")
	if key ~= W.lastIds then
		W.lastIds = key
		log("active tool: {" .. key .. "}")
	end
	local R = shared()
	if not R then return end
	-- controller: input mode and the "enter window" button
	local pad = isGamepadMode()
	local padSeq = R.pad and R.pad.seq or 0
	if pad ~= W.pad or padSeq ~= W.padSeq then
		if pad ~= W.pad then log("input mode: " .. (pad and "controller" or "mouse/keyboard")) end
		W.pad = pad
		W.padSeq = padSeq
		if not pad and R.pad then R.pad.focus = false; R.pad.want = false end
		W.update()
	end
	stepEditor(R, ids)
	local okEdit, edit = pcall(editInfo, ids)
	if not okEdit then log("station editor window failed: " .. tostring(edit)); edit = nil end
	if edit then
		local changedEdit = W.edit == nil or W.edit.key ~= edit.key
		W.edit = edit
		if not W.open then openWindow() elseif changedEdit then W.update() end
		return
	elseif W.edit then
		W.edit = nil
		closeWindow()
	end
	local inMenu = ids[1] == "Construction"
	if not inMenu then
		if R.rail ~= nil then R.rail = nil; R.railSeq = (R.railSeq or 0) + 1 end
		closeWindow()
		return
	end
	-- controller: Back on the station item leaves its tool and the menu list stays
	-- ({Construction, variant-rail}); the window goes with the tool. Only with a
	-- controller: with the mouse the third id comes and goes while the pointer is over
	-- the menu. Two checks in a row (10 frames), never while the player is inside it.
	if pad and ids[3] == nil and not (R.pad and R.pad.focus) then
		W.toolOff = (W.toolOff or 0) + 1
	else
		W.toolOff = 0
	end
	if W.toolOff >= 2 then
		closeWindow()
		return
	end
	if R.rail ~= nil then
		if not W.open then
			W.seq = R.railSeq
			openWindow()
		elseif W.seq ~= R.railSeq then
			-- other station kind or track count: rows change
			W.seq = R.railSeq
			W.update()
		end
	else
		closeWindow()
	end
end

local gameBarWidgets = nil
pcall(function() gameBarWidgets = ug_require "::/gui/game_bar/game_bar_widgets.tl" end)
local Watcher = nil
if gameBarWidgets and gameBarWidgets.GameBarInfoDisplayExtension then
	Watcher = react.RegisterPluginRecipe(gameBarWidgets.GameBarInfoDisplayExtension, "RoadStationExpanderWatcher", function()
		react.onEvent("setModuleBuilderEntity", function(_name, param)
			E.entity = param
			E.loggedEntity = nil
		end)
		react.onEvent("preferredLayerConfig", function(_name, param)
			if sending then return end
			pref.config = param and param.config or nil
		end)
		react.onStep(function()
			local ok, err = pcall(step)
			if not ok then log("step failed: " .. tostring(err)) end
		end)
		react.onUnmount(function()
			closeWindow()
		end)
		return builtin.BoxLayout{ orientation = H, children = {} }
	end)
	log("side window watcher loaded")
else
	print("[road_station_expander] game bar extension not found: no side window")
end

function data()
	return {
		Watcher = Watcher,
	}
end
