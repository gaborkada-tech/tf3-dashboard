recordDef = true

global record MissionTaskTimeOfDay is MissionInterface.TaskScript<MissionTaskTimeOfDay.State, MissionTaskTimeOfDay.Params>
	record Params
		hours : integer
		minutes : integer
		stepInMinutes : integer
	end
	record State
		initialTimeOfDay : integer
		currentTimeOfDay : integer
		targetTimeOfDay : integer
	end
end

recordDef = false
