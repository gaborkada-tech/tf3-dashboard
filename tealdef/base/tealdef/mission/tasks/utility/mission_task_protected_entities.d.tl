recordDef = true

global record MissionTaskProtectedEntities is MissionInterface.TaskScript<MissionTaskProtectedEntities.State, MissionTaskProtectedEntities.Params>
	record Params
		getEntities : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : {Engine.Entity}
	end
	record State
		protected : {Engine.Entity : GameContext.Filters.ProtectionConfig|boolean}
	end
end

recordDef = false
