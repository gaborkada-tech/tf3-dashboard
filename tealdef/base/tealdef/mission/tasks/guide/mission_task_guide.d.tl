recordDef = true

global record MissionTaskGuide is MissionInterface.TaskScript<MissionTaskGuide.State, MissionTaskGuide.Params>
	record Params
		instructionKey : string
	end
	record State
		wip : boolean
		complete : boolean
	end
end

recordDef = false
