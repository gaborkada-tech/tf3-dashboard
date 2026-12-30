recordDef = true

global record MissionTaskCheckEntities is MissionInterface.TaskScript<MissionTaskCheckEntities.State, MissionTaskCheckEntities.Params>
	record Params
		params : table
	end
	record State
		pass : boolean
	end
end

recordDef = false
