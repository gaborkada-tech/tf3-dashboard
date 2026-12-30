recordDef = true

global type ISubvention

global record AnimalDespawnNotificationParams
	entity : EntityUtil.EntityAndRevision
	animalName : string
end

global record AvailabilityNotificationParams
	models : {string}
	multipleUnits : {string}
end

global record ConAvailabilityNotificationParams
	enum ConRepType
		"ConstructionRep"
		"MetaConstructionRep"
		"StreetTemplateRep"
	end
	enum SpecialNotification
		"TramCatenary"
		"TrafficLight"
	end
	resName : ResName
	conRepType : ConRepType
	image : string
	name : string
	availabilityGroup : string
	availabilitySortKey : integer
	categories : {string}
	variations : {string}
	special : SpecialNotification
end

global record CargoRtcWarningNotificationParams
	entities : {EntityUtil.EntityAndRevision} -- vehicle enitities (all the ones with a roundtrip)
	param : integer -- always 1 to not produce multiple warnings
end

global record CargoRtcWarningNotificationSimParams
	mapping : {Engine.Entity : {string, integer}}
end

global record CargoThrownAwayNotificationParams
	entities : {EntityUtil.EntityAndRevision}
	param : integer -- always 1 to not produce multiple warnings
end

global record CargoThrownAwayNotificationSimParams
	cargo : integer
end

global record IndustryNotificationParams
	entity : EntityUtil.EntityAndRevision
	resName : string
end

global record IndustryNotificationSimParams
	mapping : {Engine.Entity : string}
end

global record IndustryNotificationParams
	entity : Engine.Entity
	revision0 : integer
	resName : string
end

global record IndustryNotificationSimParams
	mapping : {Engine.Entity : string}
end

global record LineStationProblemNotificationParams
	entities : {EntityUtil.EntityAndRevision} -- 2: line entity, station group entity
	param : integer -- LineStationProblem
end

global record LineStationProblemNotificationSimParams
	lineName : string
	stationName : string
end

global record LineProblemNotificationParams
	record LineProblemParams
		lineProblem : integer
		okModes : {TransportMode : boolean}
		relaxedModes : {TransportMode : boolean}
		allowedModes : {TransportMode : boolean}
		locationOverride : {integer, integer, integer}
		lineIssues : {{LineIssue.Type, integer, CargoTypeId}} -- can't pass an array of `LineIssue` from sim to UI (it causes a crash when copying the type), so passing a tuple of its content instead
	end

	entities : {EntityUtil.EntityAndRevision} -- should be exactly one line entity
	param : LineProblemParams
end

global record LineProblemNotificationSimParams
	lineName : string
end

global record NewCargoDemandNotificationParams
	entity : EntityUtil.EntityAndRevision
	cargoTypeId : CargoTypeId
end

global record NewCargoDemandNotificationSimParams
	name : string
end

global record NoRoadConnection
	entities : {EntityUtil.EntityAndRevision}
end

global record NoRoadConnectionSimParams
	name : string
end

global record SubventionMissedNotificationParams
	entitiesAndRevisions0 : {{Engine.Entity, integer}}	
	subventionId : string
	reason : ISubvention.FailReason
	params : any
end

global record SubventionMissedNotificationSimParams
	mapping : {Engine.Entity : string}
end

global record SubventionNotificationParams
	entitiesAndRevisions0 : {{Engine.Entity, integer}}
	uid : number
	id : string
	status : integer
	params : any
end

global record SubventionNotificationSimParams
	mapping : {Engine.Entity : string}
end

global record SubventionFailedNotificationParams
	entitiesAndRevisions0 : {{Engine.Entity, integer}}	
	status : ISubvention.Status
	taskState : ISubvention.FailReason
	uid : number
	id : string
	params : any
end

global record SubventionFailedNotificationSimParams
	mapping : {Engine.Entity : string}
end

global record TownRatingNotificationParams
	record TownRatingParams
		key : string
	end
	entities : {EntityUtil.EntityAndRevision}
	param : TownRatingParams
end

global record TownProblemNotificationParams
	entities : {EntityUtil.EntityAndRevision}
	param : TownProblem
end

global record TownNotificationSimParams
	mapping : {Engine.Entity : string}
end

global record VehicleProblemNotificationParams
	entities : {EntityUtil.EntityAndRevision}
	param : integer -- VehicleProblem
end

global record VehicleProblemNotificatioSimParams
	mapping : {Engine.Entity : string}
	typeMapping : {Engine.Entity : VehicleUtil.VehicleType}
end

global record VehicleConditionNotificationParams
	entities : {EntityUtil.EntityAndRevision}
end

global record VehicleConditionNotificationSimParams
	mapping : {Engine.Entity : string}
	typeMapping : {Engine.Entity : VehicleUtil.VehicleType}
end

global record OvercrowdingNotificationParams
	entity : EntityUtil.EntityAndRevision
end

global record StationBusyNotificationSimParams
	mapping : {Engine.Entity : string}
end

recordDef = false
