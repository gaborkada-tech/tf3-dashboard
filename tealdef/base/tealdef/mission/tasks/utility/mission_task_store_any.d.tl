recordDef = true

global record MissionTaskStoreAny is MissionInterface.TaskScript<MissionTaskStoreAny.State, MissionTaskStoreAny.Params>
	record Params
		storeFn : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : any
	end
	record State
		data : any
		waitForEngineSwap : boolean
	end
end

recordDef = false
