recordDef = true

global record MissionReactUtil

	record DialogueEventParam
		id : string
		scriptName : string
		instructionData : MissionDialogueData.InstructionData
		taskUid : string
		instructionKey : string
		syncWithCutscene : boolean
	end

	record InstructionsOverlayParam
		startTime : number
		instructionData : MissionDialogueData.InstructionData
		taskUid : string
		instructionKey : string
		setEndState : function()
	end

	record DialogueOverlayContentParam
		startTime : number
		scriptName : string
		missionDialogueData : MissionDialogueData.DialogueData
		taskUid : string
		instructionKey : string
		syncWithCutscene : boolean
		setDeactivateState : function(boolean)
		setEndState : function()
		getSkipCurrentLineRef : function() : boolean
		setSkipCurrentLineRef : function(boolean)
	end

	DialogueOverlay : RecipeWithApi0<DialogueOverlayApi>
end

recordDef = false
