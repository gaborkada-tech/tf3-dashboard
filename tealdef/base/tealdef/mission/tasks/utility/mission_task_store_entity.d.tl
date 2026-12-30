recordDef = true

global record MissionTaskStoreEntity is MissionInterface.TaskScript<MissionTaskStoreEntity.State, MissionTaskStoreEntity.Params>
	record Params
		storeFn : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : Engine.Entity
		isExpectedFn : function(entity : Engine.Entity) : boolean
	end
	record State
		snapshot : EntityUtil.EntityAndRevision -- nil if storeFn yielded no valid entity
		resolved : boolean
		waitForEngineSwap : boolean
	end
end

recordDef = false
