-- The throat of a passenger terminus of this mod: ordinary track, every node free (see station.script.lua).
-- Not in any menu: the station's menu entry builds it together with the station.
function data()
	return {
		description = {
			name = _("Throat Tracks"),
			description = "",
		},
		availability = {
			yearFrom = 0,
			yearTo = 0,
		},
		params = { },
		-- (with true the menu's info area fails when the update function does)
		costsYearProgression = false,
		updateScript = {
			fileName = "station.script@passenger_terminusTracksFn",
			params = { },
		},
	}
end
