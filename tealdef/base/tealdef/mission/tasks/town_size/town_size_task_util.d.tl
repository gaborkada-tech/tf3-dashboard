local type S = MissionTaskTownSize.State
local type P = MissionTaskTownSize.Params
local type TaskContext = MissionInterface.TaskContext

global record TownSizeTaskUtil
	onUpdate : function(ctx : TaskContext<S, P>, _readOnlyApi : MissionInterface.MissionTaskReadOnlyApi)
end
