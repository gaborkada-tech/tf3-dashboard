recordDef = true

global record MissionTaskCreateLineForTowns is MissionInterface.TaskScript<MissionTaskCreateLineForTowns.State, MissionTaskCreateLineForTowns.Params>
	record Params
		towns : {Engine.Entity}
		transportModes : {TransportMode}
	end
	record State
		result : Engine.Entity
	end
end

recordDef = false
