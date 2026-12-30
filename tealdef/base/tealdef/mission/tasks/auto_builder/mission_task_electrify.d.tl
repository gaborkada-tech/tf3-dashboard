
recordDef = true

global record MissionTaskElectrify is MissionInterface.TaskScript<MissionTaskElectrify.State, MissionTaskElectrify.Params>
	record Params
		nodePairs : {{Engine.Entity, Engine.Entity}}
	end
	record State
		isComplete : {boolean}
	end
end

recordDef = false
