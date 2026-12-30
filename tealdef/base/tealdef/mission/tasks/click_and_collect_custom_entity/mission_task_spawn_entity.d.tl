recordDef = true

global record MissionTaskSpawnEntity is MissionInterface.TaskScript<MissionTaskSpawnEntity.State, MissionTaskSpawnEntity.Params>
	record Params
		models : { string }
		positions : { { number, number, number } }
		alignTerrain : boolean
		tooltip : string
		rotateZ : number
	end

	record State
		runtimeEntityIds : { Engine.Entity }
	end
end

recordDef = false
