local ssu = require "::/gui/main/stylesheetutil.lua"

-- Road Station Expander
-- 1) A taller construction settings window. The game limits it to 460 high
--    (::/gui/construction/construction.css.lua), so the station settings need scrolling.
--    The window is anchored at the bottom, so it grows upwards, and only as far as its
--    content needs: short settings windows of other constructions do not change.
--    The width stays the game's 400.
-- 2) Compact Entrances / Exits buttons (two per row with the normal text size). The panel gives the
--    box of a parameter group the group's name as style class (group = "rse-access").
function data()
	local result = {}
	local a = ssu.makeAdder(result)

	a("Window!construct-settings", {
		maxSize = { 400, 900 },
	})

	-- Less padding on the four Entrances / Exits buttons, so two fit in a row with the
	-- normal text size. No fixed minimum width: with a large text scale the buttons
	-- must be free to wrap like every other row, otherwise the panel computes the row
	-- height for the natural wrap and the last button overlaps the next setting.
	a("Window#menu.construction.params.react !param-group!rse-access ToggleButton", {
		padding = { 4, 3, 4, 3 },
	})

	-- 3) Side window for train stations (road_station_expander_window.script): same size and
	--    look as the game's construction settings window (400 wide, name above, small buttons
	--    centred in a wrapping row, the game's separator line between groups).
	a("Window!rse-window", {
		minSize = { 400, -1 },
		maxSize = { 400, -1 },
	})
	a("Window!rse-window Window::TitleBar Window::Title", {
		padding = { 0, 5, 0, 5 },
	})
	a("Window!rse-window !rse-window-content", {
		padding = { 2, 12, 16, 16 },   -- top, right, bottom, left
	})
	a("Window!rse-window !rse-window-content > BoxLayout", {
		innerSpacing = { 0, 4 },
	})
	a("Window!rse-window !rse-param", {
		size = { 380, -1 },   -- the wrapping row needs a width
		gravity = { 0.5, 0.5 },
	})
	a("Window!rse-window !rse-param > BoxLayout", {
		innerSpacing = { 4, 4 },
	})
	-- the button group fills the row, its wrapping row sits in the middle (as in the game's panel)
	a("Window!rse-window !rse-param ToggleButtonGroup", {
		gravity = { -1, 0 },
	})
	a("Window!rse-window !rse-param ToggleButtonGroup FlowLayout", {
		gravity = { 0.5, 0 },
	})
	a("Window!rse-window ToggleButtonGroup ToggleButton", {
		backgroundImage1 = {
			fileName = "::/gui/builtin/button/compact_surface.tga",
			horizontal = { 0, 5, 7, 12 },
			vertical = { 0, 5, 7, 12 },
		},
		borderImage = {
			fileName = "::/gui/builtin/button/compact_contour.tga",
			horizontal = { 0, 5, 7, 12 },
			vertical = { 0, 5, 7, 12 },
		},
		padding = { 2, 4, 2, 4 },
		size = { -1, 24 },
	})
	a("Window!rse-window ImageView!rse-separator", {
		margin = { 6, 0, 6, 0 },
		size = { 280, -1 },
		gravity = { 0.5, 0 },
	})

	-- controller: the button glyph above the window's top left corner, like the game's
	-- "LB + Y" above its settings window; the bottom margin lifts it over our title bar
	a("Window!rse-window KeybindingHintDisplay!overflow-mode!rse-keyhint", {
		gravity = { 0, 0 },
		anchorPoint = { 0.5, 1.0 },
		margin = { 0, 0, 44, 22 },   -- top, right, bottom, left
	})

	return result
end
