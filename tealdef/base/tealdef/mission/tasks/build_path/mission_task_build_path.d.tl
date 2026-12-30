recordDef = true

global record MissionTaskBuildPath is MissionInterface.TaskScript<MissionTaskBuildPath.State, MissionTaskBuildPath.Params>

	record Params
		entitiesToConnect : { { Engine.Entity, Engine.Entity } }
		zonesToConnect : {{MissionInterface.PosRadius, MissionInterface.PosRadius}}
		getZonesToConnect : function() : {{MissionInterface.PosRadius, MissionInterface.PosRadius}}
		renderZonesForEntities : {{MissionInterface.PosRadius, MissionInterface.PosRadius}}
		getEntitiesToConnect : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : {{Engine.Entity, Engine.Entity}}
		transportMode : TransportMode
	end

	record State
		complete : { boolean }
		runtimeEntitiesToConnect : {{Engine.Entity, Engine.Entity}}
	end
end

recordDef = false
