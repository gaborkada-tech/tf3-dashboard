recordDef = true

global record MissionTaskReplaceVehicles is MissionInterface.TaskScript<MissionTaskReplaceVehicles.State, MissionTaskReplaceVehicles.Params>
	record Params
		entities : { Engine.Entity }
		modelName : string
		modelId : integer
		skipInvalidEntities : boolean
	end
	record State
	end
end

recordDef = false
