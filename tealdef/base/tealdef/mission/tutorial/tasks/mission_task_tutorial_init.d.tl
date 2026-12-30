recordDef = true

global record MissionTaskTutorialInit is MissionInterface.TaskScript<MissionTaskTutorialInit.State, MissionTaskTutorialInit.Params>
	enum BranchId
		"A"
		"B"
	end
	enum PreparationState
		"Waiting"
		"Ready"
		"Finished"
		"Error"
	end
	record Params
		capital : Engine.Entity
	end
	record State
		branch : BranchId
		preparationState : PreparationState
		industrySnapshot : EntityUtil.EntityAndRevision
		industryResolved : boolean
	end
end

recordDef = false
