recordDef = true

global record MissionTaskSpawnSims is MissionInterface.TaskScript<MissionTaskSpawnSims.State, MissionTaskSpawnSims.Params>
	record Params
		models : { string }
		transportNetworkIds : { Engine.Entity }
		seed : integer
	end

	record State
		runtimeEntityIds : { Engine.Entity }
	end
end

recordDef = false
