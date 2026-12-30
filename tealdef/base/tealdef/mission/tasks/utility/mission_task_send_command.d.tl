recordDef = true

global record MissionTaskSendCommand is MissionInterface.TaskScript<MissionTaskSendCommand.State, MissionTaskSendCommand.Params>
	record Params
		getCommand : function() : Command<ICommandData>
	end
	record State
		success : boolean
	end
end

recordDef = false
