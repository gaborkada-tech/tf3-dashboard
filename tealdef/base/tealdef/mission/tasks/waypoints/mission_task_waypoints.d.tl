recordDef = true

global record MissionTaskWaypoints is MissionInterface.TaskScript<MissionTaskWaypoints.State, MissionTaskWaypoints.Params>
	record Params
		stationGroup : Engine.Entity
		waypoints : { MissionInterface.PosRadius }
		tolerance : number
	end
	record State
		result : Engine.Entity
		waypointsCompleted : {boolean}
	end
end

recordDef = false
