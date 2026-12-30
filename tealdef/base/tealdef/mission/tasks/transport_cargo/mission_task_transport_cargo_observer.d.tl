recordDef = true

global record MissionTaskTransportCargoObserver is MissionInterface.TaskScript<MissionTaskTransportCargoObserver.State, MissionTaskTransportCargoObserver.Params>
	record Params
		tasks : {string}
	end
	record State
		success : boolean
	end
end

recordDef = false
