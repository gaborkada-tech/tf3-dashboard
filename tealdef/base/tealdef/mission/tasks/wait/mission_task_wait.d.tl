recordDef = true

global record MissionTaskWait is MissionInterface.TaskScript<MissionTaskWait.State, MissionTaskWait.Params>
	record Params
		simTimeSeconds : number -- in simulation time (affected by game speed)
		guiTimeSeconds : number -- in approximated wall clock time (not affected by game speed, except that it is delayed when the game lags)
	end
	record State
		endSimTimeMs : number
		endGuiTimeSeconds : number
	end
end

recordDef = false
