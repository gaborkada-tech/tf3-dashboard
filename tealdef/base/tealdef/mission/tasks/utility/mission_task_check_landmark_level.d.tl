recordDef = true

global record MissionTaskCheckLandmarkLevel is MissionInterface.TaskScript<MissionTaskCheckLandmarkLevel.State, MissionTaskCheckLandmarkLevel.Params>
	record Params
		entity : Engine.Entity
		level : integer
	end
	record State
		isComplete : boolean
	end
end

recordDef = false
