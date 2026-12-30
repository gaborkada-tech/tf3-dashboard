recordDef = true

global record MissionTaskBulldoze is MissionInterface.TaskScript<MissionTaskBulldoze.State, MissionTaskBulldoze.Params>

	record Params
		entitiesToBulldoze : { Engine.Entity }
		zones : { MissionInterface.Zone }
	end

	record State
		bulldozed : { Engine.Entity : boolean }
	end
end

recordDef = false
