recordDef = true

global record MissionFrameworkUtil
	getVTable : function(config : MissionInterface.TaskConfig) : MissionInterface.TaskVTable<any, any>
	makeTaskContext : function<TaskSpecificState, TaskSpecificParams>(data : MissionInterface.TaskState<TaskSpecificState, TaskSpecificParams>, guiTimeSeconds? : number) : MissionInterface.TaskContext<TaskSpecificState, TaskSpecificParams>
	findTask : function(uniqueTaskKey : string) : MissionInterface.TaskState<any, any>
end

recordDef = false
