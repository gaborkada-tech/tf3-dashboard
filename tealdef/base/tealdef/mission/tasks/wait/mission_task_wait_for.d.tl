recordDef = true

global record MissionTaskWaitFor is MissionInterface.TaskScript<MissionTaskWaitFor.State, MissionTaskWaitFor.Params>
	record Params
		waitFn : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : boolean
		zones : {MissionInterface.Zone}
		markers : { MissionInterface.Marker }
		getZones : function() : {MissionInterface.Zone}
		getMarkers : function() : { MissionInterface.Marker }

		simTimeMinutesToComplete : integer
		countdown : boolean
	end
	record State
		isComplete : boolean

		hasFailed : boolean

		currentSimTimeMs : integer
		initialSimTimeMs : integer
		endSimTimeMs : integer
	end
end

recordDef = false
