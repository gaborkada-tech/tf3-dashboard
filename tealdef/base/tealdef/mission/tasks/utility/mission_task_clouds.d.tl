recordDef = true

global record MissionTaskClouds is MissionInterface.TaskScript<MissionTaskClouds.State, MissionTaskClouds.Params>
	record Params
		seconds : integer
		coverage : number
	end
	record State
		initialTime : number
		endTime : number
		initialCoverage : number
	end
end

recordDef = false
