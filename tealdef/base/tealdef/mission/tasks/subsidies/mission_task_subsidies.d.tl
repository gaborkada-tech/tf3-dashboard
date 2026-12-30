recordDef = true

global record MissionTaskSubsidies is MissionInterface.TaskScript<MissionTaskSubsidies.State, MissionTaskSubsidies.Params>
	record Params
		subsidies : {{ResName, ISubvention.ISpecificSubventionParam}}
		getOptionalSubsidies : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : {{ResName, ISubvention.ISpecificSubventionParam}}
	end
	enum Status
		"Verifying"
		"Proposed"
		"Failed"
		"Completed"
	end
	record State
		subsidies : {{number, Status}}
		optionalSubsidiesSpawned : boolean
	end
end

recordDef = false
