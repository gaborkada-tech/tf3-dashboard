recordDef = true

global record MissionTaskTransportCargo is MissionInterface.TaskScript<MissionTaskTransportCargo.State, MissionTaskTransportCargo.Params>
	record Params
		cargoTypeRes : string
		targets : {Engine.Entity}
		getTargets : function() : {Engine.Entity}
		sources : {Engine.Entity}

		minCount : integer
		fakeMinCount : integer
		getMinCount : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : integer
	end
	record State
		result : integer
		minCount : integer
		cargoTypeId : CargoTypeId
		ids : {string : {Engine.Entity}}
	end
end

recordDef = false
