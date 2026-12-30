recordDef = true

global record MissionBootUtil
	record MissionConfig
		scriptKey : string
		taskDataFactory : function(taskKey : string) : MissionTaskUtil.StaticTaskInfo
		bootTasks : { MissionTaskUtil.FollowupDef }
	end

	record GuideConfig
		scriptKey : string
		taskDataFactory : function(taskKey : string) : MissionTaskUtil.StaticTaskInfo
		bootTasks : { MissionTaskUtil.FollowupDef }
		skipIfStartedAsMission : boolean
	end

	record Module
		getVTable : function(taskKey : string, uniqueKey : string) : MissionInterface.TaskVTable<any, any>
		spawnBootTasks : function(taskKey : string, ctx : MissionInterface.TaskContext<any, any>, missionApi : MissionInterface.MissionTaskApi)
	end

	makeMission : function(config : MissionConfig) : Module
	makeGuide : function(config : GuideConfig) : Module
end

recordDef = false
