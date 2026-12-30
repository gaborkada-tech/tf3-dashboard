recordDef = true

global record MissionTaskTownSize is MissionInterface.TaskScript<MissionTaskTownSize.State, MissionTaskTownSize.Params>
	record Params
		entity : Engine.Entity
		minSize : integer
	end
	record State
		size : integer
	end
end

recordDef = false
