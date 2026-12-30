recordDef = true

global record MissionTaskTownRating is MissionInterface.TaskScript<MissionTaskTownRating.State, MissionTaskTownRating.Params>
	record Params
		entity : Engine.Entity
		key : TownRatingKey
		minCount : integer
		cargoTypeRes : ResName
	end
	record State
		cargoTypeId : CargoTypeId
		count : integer
		canComplete : boolean
	end
end

recordDef = false
