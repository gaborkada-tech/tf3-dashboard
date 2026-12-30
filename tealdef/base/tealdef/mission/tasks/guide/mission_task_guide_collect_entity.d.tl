recordDef = true

global record MissionTaskGuideCollectEntity is MissionInterface.TaskScript<DecoratorState<MissionTaskCollectEntity.State, MissionTaskGuideCollectEntity.State>, DecoratorParam<MissionTaskCollectEntity.Params, MissionTaskGuideCollectEntity.Param>>
	record Param
		record GuideConfig
			instructionData : MissionDialogueData.InstructionData
			zone : MissionInterface.Zone
			marker : MissionInterface.Marker
		end

		delay : number
		configs : { GuideConfig }
		delayBetweenGuides : number
	end
	record State
		guide : { Engine.Entity : Param.GuideConfig }
		triggered : { Engine.Entity : boolean }
		isInitialized : boolean
		orderedEntities : {Engine.Entity}
		lastNumberObserved : integer
		timeStamp : number
		lock : boolean
	end
end

recordDef = false
