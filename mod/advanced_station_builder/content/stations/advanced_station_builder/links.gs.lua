-- The game script of Advanced Station Builder: joins the throats to the station's tracks after a build
-- (links.script.tl).
function data()
	return {
		updateScript = {
			fileName = "links.script@update",
		},
		handleEventScript = {
			fileName = "links.script@handleEvent",
		},
		guiHandleEventScript = {
			fileName = "links.script@guiHandleEvent",
		},
		guiUpdateScript = {
			fileName = "links.script@guiUpdate",
		},
	}
end
