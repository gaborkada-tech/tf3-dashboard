recordDef = true

global record SubventionUtil
	getSpawnIntervalDuration : function(modifier : number, companyRank : integer) : integer -- nil, if there is nothing to spawn at all!
	initStateIfEmpty : function(SubventionState) : SubventionState

	getDefaultSubventionStatus : function<T>(state : Subvention<T>) : Subvention.Status

	getAllCargoRequired : function(Engine.Component.StockList) : {CargoTypeId}
	didStockListProduce : function(Engine.Entity) : boolean
	getAllProducedCargo : function()  : {CargoTypeId : integer} -- At any time in the past
	getSpawnYearScaleFactor : function()  : number 

	defaultTimeout : function<T is ISubvention.ISubventionData>(state : Subvention<T>,  currentGameTime : number) : ISubvention.FailReason
	makeDefaultSubventionTemplate : function(string) : ISubvention.ISubventionData
	makeDefaultCardData : function<T is ISubvention.ISubventionData>(state : Subvention<T>, icon  : string) : SubventionCardData
	makeDefaultNotificationData : function(status : ISubvention.Status, failReason : ISubvention.FailReason, icon : string,
		getDesc : function(ISubvention.Status) : string) : NotificationGuiData
	makeDefaultMissedNotificationData : function(failReason : ISubvention.FailReason, icon : string,
		getDesc : function(ISubvention.Status) : string) : NotificationGuiData

	applyBonusMalus : function(bonusMalus : SubventionBonusMalus, positive : boolean)

	makeBonusMalusMoney : function(amount : integer) : SubventionBonusMalus
	makeBonusMalusReputation : function(townEntity : EntityUtil.EntityAndRevision, value : number) : SubventionBonusMalus
	makeBonusMalusTownExp : function(townEntity : EntityUtil.EntityAndRevision, value : number) : SubventionBonusMalus
	makeBonusMalus : function(t : SubventionBonusMalus.Type, params : SubventionBonusMalus.Param) : SubventionBonusMalus

	getData : function(upfront : {SubventionBonusMalus}, positive : boolean) : {SubventionBonusMalus.Data}

	defaultOnAccept : function<T is ISubvention.ISubventionData>(state : Subvention<T>)
	defaultOnFailure : function<T is ISubvention.ISubventionData>(state : Subvention<T>)
	defaultOnComplete : function<T is ISubvention.ISubventionData>(state : Subvention<T>)
	defaultUpdateIndustry : function<T is ISubvention.ISubventionData>(state : Subvention<T>, industryEntity : EntityUtil.EntityAndRevision)

	getDefaultExpectedTimeInMonths : function(distance : number) : integer

	getSubventionAndStatusFromGameScript : function(scriptEntity : Engine.Entity, subventionUID : number) : ISubvention, integer
	getStatusEnumFromStatusIndex : function(status : integer) : ISubvention.Status
	getIcon : function(id : string, status : ISubvention.Status) : string

	isLineADirectConnectionLine : function(lineEntity : Engine.Entity, fromTown : Engine.Entity, toTown : Engine.Entity, passengerOnly? : boolean) : boolean

	-- __DEPRECATED__ use getLinesConnectingTowns instead
	-- areTownsConnected : function(fromTown : Engine.Entity, toTown : Engine.Entity, passengerOnly? : boolean) : Engine.Entity

	getLinesConnectingTowns : function(fromTown : Engine.Entity, toTown : Engine.Entity, passengerOnly? : boolean) : {Engine.Entity}
end

recordDef = false
