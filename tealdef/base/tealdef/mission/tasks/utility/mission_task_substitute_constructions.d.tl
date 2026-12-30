recordDef = true

global record MissionTaskSubstituteConstructions is MissionInterface.TaskScript<MissionTaskSubstituteConstructions.State, MissionTaskSubstituteConstructions.Params>
	record Params
		newConstruction : ResName
		baseName : string
		getEntities : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : { Engine.Entity }
		getRuleCapacityMultiplier : function(entity : Engine.Entity, readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : { integer : number }
		transferOwnershipToPlayer : boolean
		useRefreshFn : boolean
		useReplaceFn : boolean
		makeReplaceParams : function(params : table) : table
	end
	record State
		isComplete : boolean
		entities : { Engine.Entity }
	end
end

recordDef = false
