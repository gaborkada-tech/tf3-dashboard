recordDef = true

global record MissionVehicleUtil
	createLine : function(stationGroup : Engine.Entity) : Engine.Entity
	startVehicle : function(vehicleEntity : Engine.Entity, stop? : boolean)
	deleteLine : function(oldLine : Engine.Entity)
end

recordDef = false
