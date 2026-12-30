recordDef = true

global record MissionTaskWaitEvent is MissionInterface.TaskScript<MissionTaskWaitEvent.State, MissionTaskWaitEvent.Params>
	record EventDesc
		src : string
		id : string
		name : string
		param : any
	end
	record Params
		candidates : {EventDesc}
	end
	record State
		isComplete : boolean
	end
end

recordDef = false
