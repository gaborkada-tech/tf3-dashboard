recordDef = true

global record MissionFrameworkReactUtil
	makeTaskProgressItem : function(progress : MissionInterface.TaskProgressData) : TreeNodeId
	followLink : function(link : MissionInterface.TaskInfo.LinkDef)
	handleLinkClick : function(taskInfo : MissionInterface.TaskInfo, target : string)
	fixParagraphsForInputMode : function(original : MissionInterface.TaskInfo) : MissionInterface.TaskInfo

	record MissionTaskOptionButtonsParam
		taskUid : string
		options : { MissionInterface.TaskInfo.Option }
		onSelectOption : function(option : MissionInterface.TaskInfo.Option)
	end
	MissionTaskOptionButtons : Recipe<MissionTaskOptionButtonsParam>
	MissionTaskProgress : Recipe2<MissionInterface.TaskInfo, boolean>

	record MissionTaskInstructionsOverlayButtonParam is IRecipeParamWithMeta
		gameCtx : GameContext
		taskUid : string
		instructionData : MissionDialogueData.InstructionData
		paragraph : MissionInterface.TaskInfo.Paragraph
		taskInfo : MissionInterface.TaskInfo
		autoPlay : boolean
		isTaskComplete : boolean
	end

	MissionTaskInstructionsOverlayButton : Recipe<MissionTaskInstructionsOverlayButtonParam>
end

recordDef = false
