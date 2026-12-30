-- The menu entries: their settings and how they appear in the Rail menu. Each *.metacon.tl of this folder returns
-- one of them (passenger stations and termini once for every era, so that its pictures match the buildings of the
-- time, as in the game's own menu).

local layout = require "advanced_station_builder::/stations/advanced_station_builder/layout.lua"
local param_util = require "::/scripts/construction/param_util.tl"

local menu = { }

local FOLDER = "advanced_station_builder::/stations/advanced_station_builder/"
local SCRIPT = FOLDER .. "station.script"
-- the game's own Buildings tab of the Rail menu; each entry sits right after the game's station of its kind
-- (Passenger 1000, Passenger Terminus 2000, Cargo 3000, Cargo Terminus 4000)
local CATEGORY = "rail_buildings"

local function numbers(from, to)
	local values = { }
	for i = from, to do
		values[#values + 1] = tostring(i)
	end
	return values
end

local function lengths()
	local values, meters = { }, { }
	for segments = layout.MIN_SEGMENTS, layout.MAX_SEGMENTS do
		values[#values + 1] = tostring(segments * layout.SEGMENT)
		meters[#meters + 1] = segments * layout.SEGMENT
	end
	return values, meters
end

-- A setting with its name, buttons or slider, and value on one line (the style sheet makes the sliders of this
-- mod short enough for that: gui/construction/advanced_station_builder.css.lua).
local function setting(key, name, group, values, default, tooltip, extra)
	local param = {
		key = key,
		name = name,
		group = "asb-" .. group,
		values = values,
		defaultIndex = default,
		tooltip = tooltip,
		displayMode = "Horizontal",
	}
	for k, v in pairs(extra or { }) do
		param[k] = v
	end
	return param
end

-- Whether the game hides a setting reliably: from build 40423 on (before, the panel could pass on the value of a
-- hidden setting, or drop a shown one's). Where the build cannot be told, it is taken as older.
local function hidingWorks()
	local ok, build = pcall(function()
		return getBuildVersion()
	end)
	return ok and (tonumber(build) or 0) >= 40423
end

local function check(fn)
	return { checkEnabledScript = { fileName = SCRIPT .. "@" .. fn, params = { } } }
end

-- the radii of the throat's Min. Radius slider (as in the Station Throat layout)
local RADII = { 55, 60, 70, 80, 100, 120, 150, 190, 250, 300 }

local function params(kind, variant)
	local terminus = kind == layout.PASSENGER_TERMINUS or kind == layout.CARGO_TERMINUS
	local cargo = kind == layout.CARGO or kind == layout.CARGO_TERMINUS
	local lengthValues, lengthMeters = lengths()
	local radiusValues = { }
	for i, r in ipairs(RADII) do
		radiusValues[i] = tostring(r)
	end
	local result = {
		setting("tracks", _("Station Tracks"), "station", numbers(1, layout.MAX_TRACKS[kind]), 2,
			cargo
				and _("Number of station tracks, each beside a platform where cargo is loaded and unloaded.")
				or _("Number of station tracks, each beside a platform where passengers board and leave the trains."),
			{ uiType = "Slider" }),
		setting("length", _("Length"), "station", lengthValues, 3, nil, {
			uiType = "Slider",
			formatValueScript = {
				fileName = "::/scripts/construction/param_util.script@formatLengthValueFn",
				params = { values = lengthMeters, forceSmallUnit = true },
			},
		}),

		setting("passthrough", _("Passthrough Tracks"), "passthrough", { _("None"), "1", "2" }, 1,
			-- (a grayed-out row shows no tooltip, so the settings that gray others out say so: here Position, Line At,
			-- and Flip)
			_("Ordinary tracks along the station for trains that don't stop.\nThey are not part of the station.\nWith one station track, they lie beyond the far side, so Position is grayed out.\nWith a throat, the line runs straight into them, so Line At and Flip are grayed out.")),
		setting("passthroughPosition", _("Position"), "passthrough", { _("Near"), _("Middle"), _("Far"), _("Outer") }, layout.MIDDLE,
			_("Near: between the two tracks of the pair nearest the side from which the station is placed.\nMiddle: between the two tracks of the middle pair.\nFar: between the two tracks of the pair farthest from that side.\nOuter: beyond the far side, past any buildings there."),
			check("passthroughPositionEnabledFn")),

		-- (Left, Right, and Both of a station end, and the Left and Right of running, have texts of their own: some
		-- languages use other words than for the game's Left and Right, which are directions)
		setting("throat", _("Throat"), "throat", { _("None"), _("ADVANCED_STATION_BUILDER_END_LEFT"),
			_("ADVANCED_STATION_BUILDER_END_RIGHT"), _("ADVANCED_STATION_BUILDER_END_BOTH") }, 1,
			_("Tracks beyond the ends of the station that lead its tracks to the line tracks.\nLeft and Right: the ends as seen from the street in front of the station's buildings.")),
		setting("lineTracks", _("Line Tracks"), "throat", { "1", "2" }, 2,
			_("1: a single-track line. It branches out so trains can use any station track, and Design is grayed out.\n2: a double-track line, one track for each direction."), check("throatEnabledFn")),
		setting("throatDesign", _("Design"), "throat", {
			FOLDER .. "throat_directional.tga",
			FOLDER .. "throat_fan.tga",
			FOLDER .. "throat_parallel.tga",
		}, 2, nil, {
			uiType = "IconButton",
			tooltips = {
				_("Directional: each line track leads only to its own half of the station tracks, and nothing crosses.\nTrains keep to their side, and the line meets the middle of the station, so Line At and Flip are grayed out.\nWhere all station tracks lie on one side of the line, it is built as Fan."),
				_("Fan: one crossover on the line, then a fan to each side.\nEvery station track can be reached from both line tracks, but a train arriving and a train leaving have to wait for each other.\nThe shortest throat for most stations."),
				_("Parallel: every pair of station tracks has its own track in, its own track out, and its own crossover.\nTrains for different pairs arrive and leave at the same time.\nBest for busy stations."),
			},
			checkEnabledScript = { fileName = SCRIPT .. "@designEnabledFn", params = { } },
		}),
		setting("lineAt", _("Line At"), "throat", { _("Middle"), _("Side") }, 1,
			_("Where the line tracks meet the station.\nMiddle: in its middle.\nSide: straight into the outermost pair on the side from which the station is placed (Flip: the other side).\nFlip works only with Side."),
			check("lineAtEnabledFn")),
		setting("flip", _("Flip"), "throat", { _("No"), _("Yes") }, 1,
			_("With Line At Side: the line meets the other side of the station."),
			{ uiType = "CheckBox", checkEnabledScript = { fileName = SCRIPT .. "@flipEnabledFn", params = { } } }),
		setting("asbThroatRadius", _("Min. Radius"), "throat", radiusValues, 1,
			terminus
				and _("The tightest curve of the throat.\nTrains are slow next to a station anyway, so the tightest saves the most room; a wider one is for speed.")
				or _("The tightest curve of the throat.\nTrains are slow next to a station anyway, so the tightest saves the most room; a wider one is for speed.\nPassthrough tracks keep the full speed of their track type at any setting."),
			{
				uiType = "Slider",
				formatValueScript = {
					fileName = "::/scripts/construction/param_util.script@formatLengthValueFn",
					params = { values = RADII, forceSmallUnit = true },
				},
				checkEnabledScript = { fileName = SCRIPT .. "@throatEnabledFn", params = { } },
			}),
		setting("signals", _("Signals"), "throat", { _("None"), _("ADVANCED_STATION_BUILDER_RUNNING_LEFT"),
			_("ADVANCED_STATION_BUILDER_RUNNING_RIGHT") }, 1,
			_("Adds path signals where trains enter the throat and where they leave the station.\nLeft/Right: select which track trains normally use on a double-track line.\n - a one-way signal on the line track on which trains arrive, before its first switch;\n - an exit signal on every station track at the end of the station (Directional: only on the half from which trains leave);\n - one on each passthrough track for each of its directions, just outside the station.\nWith one line track, leaving trains can pass its signal from behind."),
			check("throatEnabledFn")),

		-- (Default, or one main building of a size: the game's pictures of them, without the main building mark)
		setting("buildingChoice", _("Buildings"), "buildings", {
			FOLDER .. "buildings_default_" .. variant .. ".tga",
			FOLDER .. "buildings_main_1_" .. variant .. ".tga",
			FOLDER .. "buildings_main_2_" .. variant .. ".tga",
			FOLDER .. "buildings_main_3_" .. variant .. ".tga",
		}, 1, nil, {
			uiType = "IconButton",
			tooltips = {
				_("Default: as the game's own station, a main building that grows with the number of tracks,\nwith smaller buildings beside it on longer stations."),
				_("One small main building (20 m)."),
				_("One medium main building (20 m)."),
				_("One large main building (40 m)."),
			},
		}),
		setting("buildingPosition", _("Position"), "buildings", { _("Left End"), _("Middle"), _("Right End") }, 2,
			_("Where the buildings stand, as seen from the street in front of them.\nAt an end, they are flush with the end of the platforms.")),
	}
	if not cargo then
		-- (pictures of one platform with each choice, Default three pieces of it, the roofed and the open ones;
		-- a terminus differs only in Default. Special, the curved roof, only where the game has it: from 1990 on.)
		local era = variant:sub(-1)
		local pictures = {
			FOLDER .. "roofs_none_" .. variant .. ".tga",
			FOLDER .. (terminus and "roofs_terminus_default_" or "roofs_default_") .. variant .. ".tga",
			FOLDER .. "roofs_standard_" .. variant .. ".tga",
		}
		local default = terminus
			and _("Default: roofs as on the game's own terminus station.\nOn longer platforms, the section at the open end has no roof.")
			or _("Default: roofs as on the game's own station.\nOn longer platforms, the sections at the ends have no roof.")
		local tooltips = {
			_("None: platforms without roofs."),
			era == "c" and default .. "\n" .. _("With the large main building, some sections get the special roof.") or default,
			_("Standard: a roof over every platform section."),
		}
		if era == "c" then
			pictures[4] = FOLDER .. "roofs_special_" .. variant .. ".tga"
			tooltips[4] = _("Special: the curved special roof over every platform section.")
		end
		result[#result + 1] = setting("platformRoofs", _("Platform Roofs"), "buildings", pictures, layout.ROOFS_DEFAULT,
			nil, { uiType = "IconButton", tooltips = tooltips })
	end
	if terminus then
		-- The game's own building at one end, the throat at the other; no passthrough tracks.
		for i = #result, 1, -1 do
			local p = result[i]
			if p.key == "passthrough" or p.key == "passthroughPosition" then
				table.remove(result, i)
			elseif p.key == "throat" then
				p.values = { _("None"), _("Yes") }
				p.tooltip = _("Tracks beyond the open end of the station (the end without the building)\nthat lead its tracks to the line tracks.")
			elseif p.key == "throatDesign" then
				-- (no Directional: a train that came in on one line track could only leave on it again;
				-- layout.design)
				p.values = { FOLDER .. "throat_fan.tga", FOLDER .. "throat_parallel.tga" }
				p.defaultIndex = 1
				p.tooltips = {
					_("Fan: one crossover on the line, then a fan to each side.\nEvery station track can be reached from both line tracks, but a train arriving and a train leaving have to wait for each other.\nThe shortest throat for most stations."),
					_("Parallel: every pair of station tracks has its own track in, its own track out, and its own crossover.\nTrains for different pairs arrive and leave at the same time.\nBest for busy stations."),
				}
			elseif p.key == "signals" then
				p.tooltip = _("Adds path signals where trains enter the throat and where they leave the station.\nLeft/Right: select which track trains normally use on a double-track line.\n - a one-way signal on the line track on which trains arrive, before its first switch;\n - an exit signal on every station track at the end of the station.\nWith one line track, leaving trains can pass its signal from behind.")
			elseif p.key == "buildingChoice" or p.key == "buildingPosition" then
				-- (the building as the game's own terminus has it: its size by the number of tracks, at its end)
				table.remove(result, i)
			end
		end
	end
	-- With one line track the Design does not apply: a row of its own takes the place of Design (which is hidden
	-- then and keeps its value), grayed out, showing Fan, the way such a throat is built; nothing reads its value.
	-- Where hiding is not reliable there is no such row, and Design is only grayed out (station.script.lua).
	if hidingWorks() then
		for i, p in ipairs(result) do
			if p.key == "throatDesign" then
				-- (no tooltips: a grayed-out row shows none; Line Tracks says why it is grayed out)
				local values = { }
				for k, v in ipairs(p.values) do
					values[k] = v
				end
				table.insert(result, i + 1, setting("throatDesignOneLine", _("Design"), "throat", values,
					terminus and 1 or 2, nil, {
						uiType = "IconButton",
						checkEnabledScript = { fileName = SCRIPT .. "@designOneLineEnabledFn", params = { } },
					}))
				break
			end
		end
	end
	if terminus then
		-- (the check functions that read the Design are told it is a terminus's: station.script.lua)
		for _, p in ipairs(result) do
			if p.checkEnabledScript then
				p.checkEnabledScript.params = { terminus = true }
			end
		end
	end
	result[#result + 1] = param_util.makeTrackTypeDefaultParam()
	result[#result + 1] = param_util.makeTrackTypeHighSpeedParam()
	result[#result + 1] = param_util.makeTrackCatenaryParam()
	for i = #result - 2, #result do
		result[i].group = "asb-track"
		result[i].displayMode = "Horizontal"
	end
	if cargo then
		-- as in the game's own cargo station: a group of its own, the name above, the buttons apart from each other
		-- across the panel (the names do not fit beside it)
		result[#result + 1] = setting("specialization", _("Specialization"), "specialization",
			{ _("Universal"), _("Liquid"), _("Bulk"), _("Flatbed"), _("Goods") }, 1, nil, { displayMode = "Sparse" })
	end
	return result
end

-- (icon: the entry's picture, its path without ".tga"; the preview's is the same with "_preview")
local function entry(kind, variant, from, to, name, description, icon, order)
	return {
		configureLayerScript = {
			fileName = "::/gui/construction/construction_desc_layers.script@configureDefaultLayerFn",
			params = {
				heightmapContours = true,
			},
		},
		configureHudIconsScript = {
			fileName = "::/gui/construction/construction_desc_hud_icons.script@configureStationHudIconsFn",
			params = {
				cargo = kind == layout.CARGO or kind == layout.CARGO_TERMINUS,
				rail = true,
			},
		},
		description = {
			name = name,
			description = description,
			icon = icon .. ".tga",
			previewIcon = icon .. "_preview.tga",
		},
		availability = {
			yearFrom = from,
			yearTo = to,
		},
		soundConfig = {
			builderAudioRes = "::/gui/construction/sound/buildoze_construction_large.builder_audio",
		},
		menuCategory = {
			categories = {
				{
					category = CATEGORY,
					order = order,
				},
			},
		},
		params = params(kind, variant),
		heightModView = false,
		createTemplateScript = {
			fileName = "station.script@" .. kind .. "TemplateFn",
			params = { },
		},
	}
end

local ERAS = {
	a = { 0, 1950 },
	b = { 1950, 1990 },
	c = { 1990, 0 },
}

function menu.passenger(era)
	return entry(layout.PASSENGER, "era_" .. era, ERAS[era][1], ERAS[era][2], _("Advanced Passenger Station"),
		_("Passenger station that can be customized up to 14 tracks and 840 m, with throats (approach tracks) and signals, passthrough tracks, and choice of buildings and platform roofs."),
		FOLDER .. "station_era_" .. era, 1010)
end

function menu.cargo()
	return entry(layout.CARGO, "cargo", 0, 0, _("Advanced Cargo Station"),
		_("Cargo station that can be customized up to 12 tracks and 840 m, with throats (approach tracks) and signals, passthrough tracks, and choice of buildings."),
		FOLDER .. "station_cargo", 3010)
end

function menu.passengerTerminus(era)
	return entry(layout.PASSENGER_TERMINUS, "era_" .. era, ERAS[era][1], ERAS[era][2], _("Advanced Passenger Terminus Station"),
		_("Passenger terminus station that can be customized up to 14 tracks and 840 m, with a throat (approach tracks), signals, and choice of platform roofs."),
		FOLDER .. "station_terminus_era_" .. era, 2010)
end

function menu.cargoTerminus()
	return entry(layout.CARGO_TERMINUS, "cargo", 0, 0, _("Advanced Cargo Terminus Station"),
		_("Cargo terminus station that can be customized up to 12 tracks and 840 m, with a throat (approach tracks) and signals."),
		FOLDER .. "station_terminus_cargo", 4010)
end

return menu
