recordDef = true

global record GuideUiEvent is MissionInterface.TaskScript<GuideUiEvent.State, GuideUiEvent.Params>
	record Params
		src : string
		id : string
		name : string
		param : any
	end
	record State is IGuideState
	end
end

recordDef = false
