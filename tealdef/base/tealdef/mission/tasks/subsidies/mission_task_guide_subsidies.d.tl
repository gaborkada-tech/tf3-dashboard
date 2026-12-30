recordDef = true

global record MissionTaskGuideSubsidies is MissionInterface.TaskScript<DecoratorState<MissionTaskSubsidies.State, MissionTaskGuideSubsidies.State>, DecoratorParam<MissionTaskSubsidies.Params, MissionTaskGuideSubsidies.Param>>
	record Param
	end
	record State
		uids : {number}
		isInitialized : boolean
	end
end

recordDef = false
