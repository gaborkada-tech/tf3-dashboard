recordDef = true

global record MissionTaskSendEvent is MissionInterface.TaskScript<MissionTaskSendEvent.State, MissionTaskSendEvent.Params>
	record Params
		src : string
		id : string
		name : string
		param : any
		isGuiEvent : boolean
	end
	record State
		isComplete : boolean
	end
end

recordDef = false
