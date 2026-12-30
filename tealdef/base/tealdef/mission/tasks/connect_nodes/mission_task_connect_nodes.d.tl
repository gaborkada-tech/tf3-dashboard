recordDef = true

global record MissionTaskConnectNodes is MissionInterface.TaskScript<MissionTaskConnectNodes.State, MissionTaskConnectNodes.Params>
	enum Mode
		"Tracks"
		"Street"
	end
	record Config
		startNode : Engine.Entity
		startEdge : Engine.Entity
		targetNode : Engine.Entity
	end
	record Params
		mode : Mode
		configs : {Config}
		renderZonesForEntities : {{MissionInterface.PosRadius, MissionInterface.PosRadius}}
	end

	record State
		complete : {boolean}
	end
end

recordDef = false
