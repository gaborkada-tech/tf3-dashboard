recordDef = true

global record GuideGeneric is MissionInterface.TaskScript<GuideGeneric.State, GuideGeneric.Params>
	record Params
		waitFn : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : boolean
		guiWaitFn : function(readOnlyApi : MissionInterface.DeferredTaskApi) : boolean
	end
	record State is IGuideState
		state : any
	end
end

recordDef = false
