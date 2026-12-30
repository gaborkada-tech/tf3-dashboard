recordDef = true

global record MissionTaskFinish is MissionInterface.TaskScript<MissionTaskFinish.State, MissionTaskFinish.Params>
	record Params
		success : boolean
		isTutorial : boolean
	end
	enum StateType
		"Initial"
		"Showing"
		"Complete"
	end
	record State
		state : StateType
		success : boolean
		isTutorial : boolean
	end
end

recordDef = false
