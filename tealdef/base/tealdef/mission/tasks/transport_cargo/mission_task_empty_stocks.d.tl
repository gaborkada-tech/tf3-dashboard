recordDef = true

global record MissionTaskEmptyStocks is MissionInterface.TaskScript<MissionTaskEmptyStocks.State, MissionTaskEmptyStocks.Params>
	record Params
		targets : {Engine.Entity} -- note: targets need to be stockList entities
		getTargets : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : {Engine.Entity}

		simTimeMinutesToComplete : integer
		countdown : boolean
	end
	record State
		targets : {Engine.Entity}
		result : {Engine.Entity : boolean}
		currentSimTimeMs : integer
		initialSimTimeMs : integer
		endSimTimeMs : integer
		initialTotalStored : integer
	end
end

recordDef = false
