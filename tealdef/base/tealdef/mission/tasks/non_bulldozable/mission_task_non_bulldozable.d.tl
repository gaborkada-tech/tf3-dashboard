recordDef = true

global record MissionTaskNonBulldozable is MissionInterface.TaskScript<nil, MissionTaskNonBulldozable.Params>
	record Params
		nonBulldozableEntities : { Engine.Entity }
		getNonBulldozableEntities : function() : {Engine.Entity}
	end
	record State
	end
end

recordDef = false
