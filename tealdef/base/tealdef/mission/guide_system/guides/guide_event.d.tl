recordDef = true

global record GuideEvent is MissionInterface.TaskScript<GuideEvent.State, GuideEvent.Params>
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
