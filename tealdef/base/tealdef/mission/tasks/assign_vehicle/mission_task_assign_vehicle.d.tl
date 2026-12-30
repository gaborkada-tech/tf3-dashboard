recordDef = true

global record MissionTaskAssignVehicle is MissionInterface.TaskScript<MissionTaskAssignVehicle.State, MissionTaskAssignVehicle.Params>
	record Params
		line : Engine.Entity -- either specific line

		-- or any line with these multiple start and end positions
		pos1 : { MissionInterface.PosRadius }
		pos2 : { MissionInterface.PosRadius }
		getPos1 : function() : {MissionInterface.PosRadius}
		getPos2 : function() : {MissionInterface.PosRadius}

		-- or any line from a previous task
		getRuntimeLine : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : Engine.Entity

		carrier : Carrier

		minCount : integer

		draw : boolean
		cargoTypeRes : ResName

	end

	record State
		runtimeLines : { Engine.Entity } -- runtime specific line
		result : {Engine.Entity}
	end
end

recordDef = false
