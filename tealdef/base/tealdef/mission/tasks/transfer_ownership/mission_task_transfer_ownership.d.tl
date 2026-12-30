recordDef = true

global record MissionTaskTransferOwnership is MissionInterface.TaskScript<MissionTaskTransferOwnership.State, MissionTaskTransferOwnership.Params>
	record Params
		assignLineToPlayer : { Engine.Entity }
		removeLineFromPlayer : { Engine.Entity }
		assignEntityToPlayer : { Engine.Entity }
		removeEntityFromPlayer : { Engine.Entity }
		getTransferLineAndPlayerOwnership : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : { Engine.Entity }, boolean -- Second return value, if true: assign, else: remove
		getTransferEntityAndPlayerOwnership : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : { Engine.Entity }, boolean -- Second return value, if true: assign, else: remove
	end
	record State
		isComplete : boolean
	end
end

recordDef = false
