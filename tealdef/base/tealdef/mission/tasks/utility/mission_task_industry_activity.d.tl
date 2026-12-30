recordDef = true

global record MissionTaskIndustryActivity is MissionInterface.TaskScript<any, MissionTaskIndustryActivity.Params>
	record Params
		entity : Engine.Entity
		disableStocks : boolean
		disableStation : boolean
	end
	record State
	end
end

recordDef = false
