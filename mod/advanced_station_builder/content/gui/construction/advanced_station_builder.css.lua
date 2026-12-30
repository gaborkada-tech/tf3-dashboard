local ssu = require "::/gui/main/stylesheetutil.lua"

function data()
	local result = { }

	local a = ssu.makeAdder(result)
	local colorDefault = api.gui.genericRep.get(api.gui.genericRep.find("::/gui/main/default_colors.gres")).data

	-- A row of the settings panel of a construction is 380 wide. The game makes the sliders in it 280 wide
	-- (::/gui/construction/construction.css.lua), which leaves no room for the name before the slider (110) and its
	-- value behind it (55): the value is cut off. A shorter slider fits all three on one line.
	-- Only for this mod: the panel gives the box around the settings of a group the name of the group as style
	-- class, and the groups of this mod's settings have names of their own (menu.lua: "asb-...").
	local panel = "Window#menu.construction.params.react !param-group!asb-station "
	local width, handle = 180, 12
	a(panel .. "Slider!horizontal, Window#menu.construction.params.react !param-group!asb-throat Slider!horizontal", {
		size = { width, -1 },
	})

	-- The Station Tracks slider of a cargo station while the other settings limit it
	-- (advanced_station_builder_limits.script.tl): a slider over the numbers of tracks that fit, and a grayed piece
	-- of the bar after it. Together they are as wide as the slider above; the slider gets the share of the usable
	-- positions (the handle is 12 wide). The two parts meet without rounded ends: the groove of the slider is square
	-- at its end, the grayed rest square at its start (masks made from the game's groove,
	-- ::/gui/builtin/slider/groove_horizontal.tga).
	local function bar(name)
		return {
			fileName = "advanced_station_builder::/gui/construction/" .. name .. ".tga",
			horizontal = { 0, 2, 3, 5 },
			vertical = { 0, 2, 4, 6 },
		}
	end
	a("R::AdvancedStationBuilderTracksRow > BoxLayout", {
		innerSpacing = { 0, 0 },
	})
	a("R::AdvancedStationBuilderTracksRow Slider!horizontal!asb-limited Slider::Groove", { backgroundImage1 = bar("asb_bar_used") })
	a("R::AdvancedStationBuilderTracksRow !asb-unusable", {
		gravity = { 0, 0.5 },
		backgroundImage1 = bar("asb_bar_rest"),
		backgroundColor1 = colorDefault.NeutralDark,
	})
	a("R::AdvancedStationBuilderTracksRow !asb-tracks-text", {
		minSize = { 55, -1 },
		textAlignment = { -1, -1 },
		margin = { 0, 0, 0, 4 },
	})
	-- one rule set per share of the bar that the limits can produce: { widest, positions of the slider }
	-- (every one limits.lua gives for any settings the menu offers; check.py checks this list)
	local SHARES = {
		{ 11, 12 }, { 12, 12 },
	}
	for _, share in ipairs(SHARES) do
		local widest, count = share[1], share[2]
		local step = (width - handle) / (count - 1)
		local usable = math.floor(handle + step * (widest - 1) + 0.5)
		local name = widest .. "-of-" .. count
		-- (named like the rule for the width of all sliders above, which would win over a shorter name)
		a(panel .. "Slider!horizontal!asb-usable-" .. name, {
			size = { usable, -1 },
		})
		a("R::AdvancedStationBuilderTracksRow !asb-unusable-" .. name, {
			size = { width - usable, 6 },
			-- nothing grayed when every number of tracks fits
			visibility = widest < count and "visible" or "transparent",
		})
	end

	return result
end
