recordDef = true

global record MissionTaskVehicleModifier is MissionInterface.TaskScript<MissionTaskVehicleModifier.State, MissionTaskVehicleModifier.Params>
	record Params
		entities : { Engine.Entity }
		all : boolean
		modifiers : { VehicleModifierChanger.Modification : number }
		carrier : Carrier
	end
	record State
		knownEntities : { Engine.Entity : boolean }
	end
end

recordDef = false
