-- Road Station Expander: runs road_station_expander_reset.script once while the
-- game builds its GUI (before the construction menu exists). No recipe is replaced.
function data()
	return {
		type = "react-replacement-config",
		data = {
			filePath = "road_station_expander::/gui/road_station_expander/road_station_expander_reset.script",
			doReplaceFn = "hook",
			order = 0,
		}
	}
end
