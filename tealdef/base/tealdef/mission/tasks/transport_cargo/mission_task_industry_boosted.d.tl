recordDef = true

global record MissionTaskIndustryBoosted is MissionInterface.TaskScript<MissionTaskIndustryBoosted.State, MissionTaskIndustryBoosted.Params>
	record Params
		boosterIndex : integer
		constructionEntities : { Engine.Entity }
	end
	record State
		isComplete : boolean
	end
end

recordDef = false
