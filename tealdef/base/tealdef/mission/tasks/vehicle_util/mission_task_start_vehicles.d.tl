recordDef = true

global record MissionTaskStartVehicles is MissionInterface.TaskScript<MissionTaskStartVehicles.State, MissionTaskStartVehicles.Params>
	record Params
		vehicles : { Engine.Entity }
		conditionFn : function() : boolean
		overruleComplete : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : boolean
		stop : boolean
		skipInvalidEntities : boolean
	end
	record State
		isComplete : boolean
	end
end

recordDef = false
