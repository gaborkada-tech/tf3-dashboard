recordDef = true

global record MissionTaskTownDevelopment is MissionInterface.TaskScript<any, MissionTaskTownDevelopment.Params>
	record Params
		townDevelopmentMap : { Engine.Entity : boolean }
	end
	record State
	end
end

recordDef = false
