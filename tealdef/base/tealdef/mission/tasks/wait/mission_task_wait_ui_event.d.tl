recordDef = true

global record MissionTaskWaitUiEvent is MissionInterface.TaskScript<MissionTaskWaitUiEvent.State, MissionTaskWaitUiEvent.Params>
	record EventDesc
		src : string
		id : string
		name : string
		param : any
	end
	record Params
		candidates : { EventDesc }
		instructionKeyOnComplete : string
		timeoutIfNoEvent : number
		paramValidateFn : function(param : any) : boolean
	end

	record State
		observed : EventDesc
		timeoutEndTime : number
	end
end

recordDef = false
