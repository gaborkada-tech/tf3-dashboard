recordDef = true

global record GuideTimer is MissionInterface.TaskScript<GuideTimer.State, GuideTimer.Params>
	enum Importance
		"Now"
		"VeryHigh"
		"High"
		"Medium"
		"Low"
	end

	record Params
		importance : Importance
		constructionFileCandidates : {ResName : boolean}
		shouldSkipGuide : function(state: MissionInterface.TaskContext<State, Params>) : boolean
	end
	record State is IGuideState
	end
end

recordDef = false
