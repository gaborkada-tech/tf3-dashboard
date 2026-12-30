recordDef = true

global record MissionTaskVehiclePosition is MissionInterface.TaskScript<MissionTaskVehiclePosition.State, MissionTaskVehiclePosition.Params>
	record Params
		vehicle : Engine.Entity
		position : { number, number }
		distance : number
	end
	record State
	end
end

recordDef = false
