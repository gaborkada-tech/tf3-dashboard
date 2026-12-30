recordDef = true

global record MissionTaskObserveEntity is MissionInterface.TaskScript<MissionTaskObserveEntity.State, MissionTaskObserveEntity.Params>
	record Params
		markers : {MissionInterface.Marker}
		entities : { Engine.Entity }
		observe : function(Engine.Entity) : boolean
		allowEntityBulldoze : boolean
	end

	record State
		observed : { Engine.Entity : boolean }
	end
end

recordDef = false
