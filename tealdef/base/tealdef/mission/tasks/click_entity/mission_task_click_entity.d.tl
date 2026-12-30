recordDef = true

global record MissionTaskClickEntity is MissionInterface.TaskScript<MissionTaskClickEntity.State, MissionTaskClickEntity.Params>
	record Params
		markers : { MissionInterface.Marker } -- at the moment: either markers or candidates can be provided.
		getMarkers : function() : {MissionInterface.Marker}
		candidates : { Engine.Entity }
		getCandidates : function() : {Engine.Entity}
		allowEntityBulldoze : boolean
		clickJustOne : boolean
	end

	record State
		record Result
			entity : Engine.Entity
			marker : string
		end
		observed : { Result }
		error : boolean
	end
end

recordDef = false
