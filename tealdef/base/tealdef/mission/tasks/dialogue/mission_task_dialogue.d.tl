recordDef = true

global record MissionTaskDialogue is MissionInterface.TaskScript<MissionTaskDialogue.State, MissionTaskDialogue.Params>
	record Params
		filePath : string
		syncWithCutscene : boolean
	end
	enum State
		"Initial"
		"Playing"
		"Complete"
	end
end

recordDef = false
