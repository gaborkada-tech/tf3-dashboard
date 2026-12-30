recordDef = true

global record MissionTaskStopConfig is MissionInterface.TaskScript<MissionTaskStopConfig.State, MissionTaskStopConfig.Params>
	record Params
		loadStop : MissionInterface.PosRadius
		getLine : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : Engine.Entity
		cargoTypeRes : ResName
	end
	record State
		cargoTypeId : CargoTypeId
		line : Engine.Entity
		isComplete : boolean
	end
end

recordDef = false
