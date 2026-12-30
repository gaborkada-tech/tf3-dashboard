
recordDef = true

global record MissionTaskTrackBuilder is MissionInterface.TaskScript<MissionTaskTrackBuilder.State, MissionTaskTrackBuilder.Params>
	record Segment
		position0 : {number, number, number}
		position1 : {number, number, number}
		tangent0 : {number, number, number}
		tangent1 : {number, number, number}
	end
	record Params
		roadTemplate : ResName
		segments : {Segment}
		firstNode : Engine.Entity
		lastNode : Engine.Entity
		ownerTask : ResName
		onEvent : boolean
		inverted : boolean
		tunnel : boolean
	end
	record State
		isComplete : boolean
		previousNodes : {Engine.Entity}
		builtSegmentCount : integer
		targetSegmentCount : integer
	end
end

recordDef = false
