recordDef = true

global record MissionTaskCreateLine is MissionInterface.TaskScript<MissionTaskCreateLine.State, MissionTaskCreateLine.Params>
	record Params
		target : MissionInterface.PosRadius
		stations : { MissionInterface.PosRadius }
		getStations : function() : {MissionInterface.PosRadius}
		showZones : boolean
		deleteLine : boolean
		transportModes : {TransportMode}
	end
	record State
		result : Engine.Entity
	end
end

recordDef = false
