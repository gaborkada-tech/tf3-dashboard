recordDef = true

global record MissionTaskAutoBulldoze is MissionInterface.TaskScript<MissionTaskAutoBulldoze.State, MissionTaskAutoBulldoze.Params>
	record Params
		constructionEntities : {Engine.Entity}
	end
	record State
		isComplete : boolean
	end
end

recordDef = false
