recordDef = true

global record MissionTaskCargoNeeds is MissionInterface.TaskScript<MissionTaskCargoNeeds.State, MissionTaskCargoNeeds.Params>
	record Params
		townEntity : Engine.Entity
		cargoNeeds : {ResName}
		landUse : {integer} -- 1 : residential, 2 : commercial , 3 : industrial
	end
	record State
	end
end

recordDef = false
