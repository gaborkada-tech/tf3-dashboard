recordDef = true

global record SubventionBonusMalus
	enum Type
		"Money"
		"Reputation"
		"TownExperience"
	end
	record Money
		amount : integer
	end
	record Reputation
		townEntity : EntityUtil.EntityAndRevision
		amount : number
	end
	record TownExperience
		townEntity : EntityUtil.EntityAndRevision
		amount : number
	end
	record Param
		amount : integer
		townEntity : EntityUtil.EntityAndRevision
	end

	type : Type
	params : Param

	record Data
		text : string
	end
end

global interface ISubvention
	interface ISubventionData
		upfront : {SubventionBonusMalus}
		complete : {SubventionBonusMalus}
		failure : {SubventionBonusMalus}

		name : string
		expireDurationProposed : number
		expireDuration  : number
		effectDuration  : integer
		toDeliver : integer
		delivered : integer
	end
	interface ISpecificSubventionParam
		expireDurationProposed : number -- -1 means, does not expire
		uid : number
	end

	data : ISubventionData
	id : string
	acceptedTime : number
	spawnTime : number
	completedTime : number
	uid : number

	enum Status
		"Proposed"
		"Active"
		"Complete"
		"Failed"
	end

	enum FailReason
		"None"
		"Timeout"
		"InvalidEntity"
	end
end

global record Subvention<T is ISubvention.ISubventionData> is ISubvention
	data : T
end

global record SubventionState
	lastSpawnTime : number
	proposedSubventions : {ISubvention}
	activeSubventions : {ISubvention}
	completedSubventions : {ISubvention}
	failedSubventions : {ISubvention}
	usedUids : {string : {string : boolean}}
	version : integer
	spawnIntervalModifier : number -- 1.0 is "neutral" (doing nothing)
	pause : boolean
end

global record SubventionIcons
	fallback : string
	proposed : string
	active : string
	complete : string
	failed : string
end

global record SubventionDesc
	scriptFile : string
	icons : SubventionIcons
end

global record SubventionCardData
	record Entry
		icon : string
		name : string
	end
	title : Entry
	deadline : Entry
	description : string

	record Expiration
		value : number
		name : string
	end
	expireDuration : Expiration

	record Progress
		value : number
		text : string
	end
	progress : Progress

	record Location
		from : {Engine.Entity, string}
		to : {Engine.Entity, string}
	end
	location : Location
	cargoIcons : {string}
	cargoToDeliver : integer

	upfront : {SubventionBonusMalus.Data}
	failure : {SubventionBonusMalus.Data}
	complete : {SubventionBonusMalus.Data}
	
	status : ISubvention.Status

	layerConfig : LayerConfig
end

global record SubventionScript<T>
	handleLegacy : function(state : Subvention<T>) : Subvention<T>

	canSpawn : function() : boolean
	onSpawn : function() : T, number
	spawnSpecific : function(param : ISubvention.ISpecificSubventionParam) : T, number

	isComplete : function(state: Subvention<T>) : boolean
	onComplete : function(state: Subvention<T>)

	onFailure : function(state : Subvention<T>)
	onAccept : function(state : Subvention<T>)

	onUpdate : function(state: Subvention<T>)
	shouldDespawn : function(state: Subvention<T>, currentGameTime : number) : string
	onDespawn : function(state: Subvention<T>)

	eventsToHandle : function() : {string}
	handleEvent : function(src : string, id : string, name : string, param : any, state : Subvention<T>) : any

	getNotificationParams : function(state : Subvention<T>) : any
	getNotificationData : function(subventionId : string, params : any, status : ISubvention.Status, reason : ISubvention.FailReason, entityNames : {Engine.Entity : string}) : NotificationGuiData
	getNotificationMissedData : function(subventionId : string, params : any, reason : ISubvention.FailReason, entityNames : {Engine.Entity : string}) : NotificationGuiData
	
	--- Returns information about the subvention to display icons and cards, lgihtweird only returns icons, descriptions and progress
	getCardData : function(state : Subvention<T>, lightweight? : boolean) : SubventionCardData
	getRelevantEntities : function(state : Subvention<T>) : {Engine.Entity}, {CargoTypeId : CargoUtil.StockProperties}
	getRelevantEntityNames : function(state : Subvention<T>) : {Engine.Entity : string}
end

recordDef = false
