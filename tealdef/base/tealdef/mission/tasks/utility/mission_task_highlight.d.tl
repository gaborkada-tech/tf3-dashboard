recordDef = true

global record MissionTaskHighlight is MissionInterface.TaskScript<nil, MissionTaskHighlight.Params>
	record Params
		markers : { MissionInterface.Marker }
		zones : {MissionInterface.Zone}
		getMarkers : function() : { MissionInterface.Marker }
		getZones : function() : {MissionInterface.Zone}
	end

	record State
	end
end

recordDef = false
