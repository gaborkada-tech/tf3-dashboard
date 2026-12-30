recordDef = true

global record MissionTaskSellVehicles is MissionInterface.TaskScript<MissionTaskSellVehicles.State, MissionTaskSellVehicles.Params>
	record Params
		entities : { Engine.Entity }
		deleteLines : boolean
		skipInvalidEntities : boolean
	end
	record State
	end
end

recordDef = false
