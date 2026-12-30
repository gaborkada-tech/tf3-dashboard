recordDef = true

global record MissionTaskCollectEntity is MissionInterface.TaskScript<MissionTaskCollectEntity.State, MissionTaskCollectEntity.Params>
	-- Make sure the entities used here are non-bulldozable!
	record Params
		markers : {MissionInterface.Marker}
		models : { string }
		positions : { { number, number, number } }
		zones : { MissionInterface.Zone }
		entities : { Engine.Entity }
		getEntities : function(readOnlyApi : MissionInterface.MissionTaskReadOnlyApi) : { Engine.Entity }
		justRemove : boolean
		soundEffectFile : string
		terrainHeightCheck : boolean
		useSelectorEntityFilter : boolean
	end

	record State
		observed : { Engine.Entity : boolean }
		runtimeEntityIds : { Engine.Entity }
		removed : { Engine.Entity : boolean }
	end
end

recordDef = false
