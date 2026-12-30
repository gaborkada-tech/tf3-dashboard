-- Road&Rail Station Expander: an invisible element in the bottom game bar that is always mounted.
-- It shows the side window while a train station is chosen in the construction menu.
function data()
	return {
		type = "react-plugin ::GameBarInfoDisplayExtension",
		data = {
			filePath = resolve("road_station_expander_window.script@Watcher"),
			order = 98,
			priority = 1,
		},
	}
end
