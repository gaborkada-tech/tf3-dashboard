recordDef = true

global record MissionTaskTownRatingObserver is MissionInterface.TaskScript<MissionTaskTownRatingObserver.State, MissionTaskTownRatingObserver.Params>
	record Params
		ratingTasks : {string}
		simTimeMinutesToComplete : integer
	end
	record State
		endTick : integer
		cumulativeRating : integer
		success : boolean
		initialSimTimeMs : integer
		endSimTimeMs : integer
		currentSimTimeMs : integer
		stars : integer
	end
end

recordDef = false
