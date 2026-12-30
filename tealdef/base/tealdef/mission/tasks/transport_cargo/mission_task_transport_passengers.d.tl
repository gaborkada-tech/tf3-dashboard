recordDef = true

global record MissionTaskTransportPassengers is MissionInterface.TaskScript<MissionTaskTransportPassengers.State, MissionTaskTransportPassengers.Params>
	record Params
		fromTownEntity : Engine.Entity
		toTownEntity : Engine.Entity
		minCount : integer
	end
	record State
		passengerMap : {Engine.Entity : boolean}
		result : integer
	end
end

recordDef = false
