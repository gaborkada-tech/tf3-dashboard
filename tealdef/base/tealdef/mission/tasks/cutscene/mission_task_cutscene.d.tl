recordDef = true

global record MissionTaskCutscene is MissionInterface.TaskScript<MissionTaskCutscene.State, MissionTaskCutscene.Params>
	record Params
		filePath : string
		gameSpeed : integer
		getEntityToEntityMap : function(getTaskState : function(uniqueTaskKey : string) : MissionInterface.TaskState<any, any>) : {Engine.Entity : Engine.Entity}
	end
	enum State
		"Initial"
		"Playing"
		"Complete"
	end
end

recordDef = false
