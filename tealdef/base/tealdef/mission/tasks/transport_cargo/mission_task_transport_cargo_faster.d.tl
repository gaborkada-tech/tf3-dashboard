recordDef = true

global record MissionTaskTransportCargoFaster is MissionInterface.TaskScript<MissionTaskTransportCargoFaster.State, MissionTaskTransportCargoFaster.Params>
	record Params
		cargoTypeRes : string
		target : Engine.Entity

		minCount : integer
		getMinCount : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : integer

		simTimeMinutesToComplete : integer

		debugInfoDeliveryRate : boolean

		countdown : boolean
	end
	record State
		playerCount : integer
		minCount : integer

		currentSimTimeMs : integer
		initialSimTimeMs : integer
		endSimTimeMs : integer

		adversaryCount : integer

		cargoTypeId : CargoTypeId
	end
end

recordDef = false
