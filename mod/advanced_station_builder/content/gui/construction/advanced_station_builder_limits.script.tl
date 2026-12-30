-- The Station Tracks slider of a cargo station of this mod, limited by the other settings (limits.lua).
--
-- An invisible plugin at the entry point for mods, there for its step: after another setting has changed, the
-- slider is put back to the most tracks that fit, and the menu's own functions offer no step to do that from. It
-- also leaves construction mode after a station of this mod has been built (see below).
--
-- And the row of the slider itself: the slider runs from 1 to the most tracks that fit, and the rest of the bar is
-- drawn as a grayed piece after it, so the bar is as long as ever and shows what part of it cannot be used. The
-- menu's function for a row is wrapped in advanced_station_builder_hook.script.tl, which asks tracksRow for it.
-- (The same mechanism as the Radius slider of Advanced Track Patterns.)
local react = ug_require "::/gui/main/react.lua" as React
local builtin = ug_require "::/gui/main/builtin.lua" as Builtin
local entry_point = ug_require "::/gui/main/mod_entry_point.tl" as ModEntryPoint

local LIMITS = "advanced_station_builder::/stations/advanced_station_builder/limits.lua"

-- What failed in a step, written to the game's log once each (the slider then stays as the menu has it)
local reported : {string : boolean} = {}
local function report(what : string, ok : boolean, problem : any)
	if not ok and not reported[what] then
		reported[what] = true
		log.message("Advanced Station Builder: " .. what .. " failed: " .. tostring(problem))
	end
end

local AdvancedStationBuilderLimits = react.RegisterPluginRecipe(entry_point.ModEntryPointExtension, "AdvancedStationBuilderLimits", function() : TreeNodeId
	react.onStep(function()
		local ok, problem = pcall(function() : any
			local limits = ug_require(LIMITS) as {string : function(...: any) : any...}
			limits["step"](react)
			return nil
		end)
		report("putting the Station Tracks slider back", ok, problem)
	end)
	-- After a station of this mod is built, construction mode is left at once, the way Escape leaves it: a ghost
	-- left on top of a large station just built takes the game seconds for every update (and the throat work
	-- waits for it, links.script.tl). The game script tells of every station of this mod built; only a build from an
	-- entry of this mod in the construction menu (shown) counts, or any build while the menu is shown should the
	-- menu's hook not work (limits.ownEntry).
	-- (whatever goes wrong here, construction mode stays as the game leaves it: the throat work then starts after
	-- links.script.tl's MAX_WAIT frames)
	react.onEvent("advancedStationBuilderBuilt", function(__ : string, __ : any)
		local outcome : {any} = { pcall(function()
			local limits = ug_require(LIMITS) as {string : function(...: any) : any...}
			local shown : {any} = { pcall(api.gui.byId.isVisibleRecursive, "menu.construction.react") }
			if limits["ownEntry"]() as boolean and shown[1] and shown[2] == true then
				limits["shut"]()
				react.fireEvent(nil, "constructionMenuQuit")
			end
		end) }
		if not outcome[1] then
			log.message("Advanced Station Builder: construction mode not left after the build: " .. tostring(outcome[2]))
		end
	end)
	-- (the menu shut: no entry of this mod in use until it takes over settings again)
	react.onEvent("constructionMenuQuit", function(__ : string, __ : any)
		pcall(function()
			local limits = ug_require(LIMITS) as {string : function(...: any) : any...}
			limits["shut"]()
		end)
	end)
	return builtin.BoxLayout { children = {} }
end)

local record RowParams is IRecipeParamWithMeta
	texts : {string}
	format : function(number) : string
	widest : integer
	value : integer
	onValueChange : function(number)
	disableGamepadNavigation : boolean
end

local AdvancedStationBuilderTracksRow = react.RegisterRecipe("AdvancedStationBuilderTracksRow", function(p : RowParams) : TreeNodeId
	-- The menu draws a row anew only when its own setting changes; the limit follows the others, so the row
	-- asks for it with every step and draws itself anew when it has changed.
	local widestState = react.useState(p.widest) as ReactStateT<integer>
	react.onStep(function()
		local ok, problem = pcall(function() : any
			local limits = ug_require(LIMITS) as {string : function(...: any) : any...}
			local widest = limits["rowLimit"](#p.texts) as integer
			if widest ~= nil and widest ~= widestState:old() then
				widestState:set(widest)
			end
			return nil
		end)
		report("following the limit in the Station Tracks row", ok, problem)
	end)
	local widest = widestState:old()
	local value = math.min(math.max(p.value, 1), widest)
	-- the style sheet has a width for every share of the bar (advanced_station_builder.css.lua); the slider's own
	-- groove is square where the grayed piece meets it
	local share = tostring(widest) .. "-of-" .. tostring(#p.texts)
	return builtin.BoxLayout {
		orientation = builtin.type.Orientation.Horizontal,
		children = {
			builtin.Slider {
				meta = { class = "asb-usable-" .. share .. (widest < #p.texts and ", asb-limited" or "") },
				value = value,
				min = 1,
				max = widest,
				step = 1,
				pageStep = 10,
				disableGamepadNavigation = p.disableGamepadNavigation,
				onValueChange = function(index : integer)
					p.onValueChange(index)
				end,
			},
			builtin.Component {
				meta = { class = "asb-unusable, asb-unusable-" .. share },
				layout = builtin.BoxLayout { children = {} },
			},
			builtin.TextView {
				meta = { class = "slider-label-right, font-scale-body, asb-tracks-text" },
				text = p.format ~= nil and p.format(value) or p.texts[value],
			},
		}
	}
end)

-- The row of a Station Tracks slider that runs from 1 to `widest`. param: what the menu hands to its own function
-- for the row (script_param_util.buildScriptParamCompSimple); wrap: that module's function for name and content.
local function tracksRow(param : ScriptParamUtil.CompSimpleParam, widest : integer, wrap : function(string, boolean, TreeNodeId, boolean, function(boolean), string) : TreeNodeId) : TreeNodeId
	local scriptParam = param.scriptParam
	local row = AdvancedStationBuilderTracksRow {
		meta = {
			class = "right-parameters, ui-type-" .. tostring(scriptParam.uiType as integer),
			onAttention = param.onHover,
			tag = "scriptParams.rightParameters." .. scriptParam.name,
		},
		texts = scriptParam.values,
		format = scriptParam.formatValueFn,
		widest = widest,
		value = math.floor(param.currentValue),
		onValueChange = param.onValueChange,
		disableGamepadNavigation = param.disableGamepadNavigation,
	}
	return wrap(scriptParam.name, param.vertical, row, param.addSpacer, param.onHover, nil)
end

return { AdvancedStationBuilderLimits = AdvancedStationBuilderLimits, tracksRow = tracksRow }
