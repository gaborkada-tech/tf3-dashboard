recordDef = true

global record LandmarksNotificationParam
	sound : FilePath
	entity : EntityUtil.EntityAndRevision
end

global record LandmarksState
	entity2cargoType2count : {Engine.Entity : {CargoTypeId : integer}}
	town2carrier2modifiers : {Engine.Entity : {Carrier : {string : number}}}
	transportVehicle2town : {Engine.Entity : Engine.Entity}
end

recordDef = false
