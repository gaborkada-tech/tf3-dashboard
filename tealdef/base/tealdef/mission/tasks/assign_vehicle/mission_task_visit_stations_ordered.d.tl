recordDef = true

global record MissionTaskVisitStationsOrdered is MissionInterface.TaskScript<MissionTaskVisitStationsOrdered.State, MissionTaskVisitStationsOrdered.Params>
	record Params
		pos1 : MissionInterface.PosRadius
		pos2 : MissionInterface.PosRadius
		carrier : Carrier
	end
	record State
		runtimeLine : Engine.Entity
		visitState : { Engine.Entity : integer }
		complete : boolean
	end
end

recordDef = false
