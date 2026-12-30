recordDef = true

global record MissionTaskLandmarkRequirements is MissionInterface.TaskScript<MissionTaskLandmarkRequirements.State, MissionTaskLandmarkRequirements.Params>
	record Params
		entity : Engine.Entity
		baseName : string
		getRequirements : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : integer
	end
	record State
		isComplete : boolean
	end
end

recordDef = false
