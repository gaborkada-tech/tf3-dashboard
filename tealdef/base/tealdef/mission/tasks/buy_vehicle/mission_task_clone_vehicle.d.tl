recordDef = true

global record MissionTaskCloneVehicle is MissionInterface.TaskScript<MissionTaskCloneVehicle.State, MissionTaskCloneVehicle.Params>
	record Params
		carrier : Carrier
		cargoTypeRes : string
	end
	record State
		isComplete : boolean
	end
end

recordDef = false
