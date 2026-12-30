recordDef = true

global enum TownRatingKey
	"urban_care"
	"traffic_congestion"
	"people_happiness"
	"cargo_delivery"
	"noise"
	"pollution"
end

global record TownUtil
	record Rating
		name : string
		icon : string
		iconLarge : string
		range : {integer, integer}
		added : boolean
		hidden : boolean

		getRating : function(Engine.Entity, TownState) : number
		getRatingFnName : ResName
		getRatingFnExtraParam : any

		key: string
		debugGetInfo : function(Engine.Entity, TownState) : string

		onClickEvent : {string, any}
	end
	GetRatings : function() : {Rating}
	GetRating : function(key : string) : Rating
	GetRatingsToLog : function() : {Rating}
	SeveredConnectionPenalty : number
	NumLinesForHappinessStats : integer
	GrowthLevelCacheKey : string

	record RatingDeliveries
		ratingLevelNumber : integer
		noDeliveries : boolean
	end

	enum EmitterCategory
		"company_vehicles"
		"residents_vehicles"
		"industries"
		"depots"
		"maintenance_buildings"
		"stations"
		"tracks"
		"warehouses"
		"other"
	end

	LineUsageRatingMultiplier : number

	getMultiplierToRankClass : function(multiplier : number) : string
	getRatingSensitivityOptionName : function(ratingName : TownRatingKey) : string
	getRatingLabel : function(RatingLevel) : string
	getRatingNameFromKey : function(name : TownRatingKey) : string
	getRatingUrbanCare : function(entity : Engine.Entity, townState : TownState) : number
	getRatingNoise: function(entity : Engine.Entity, townState : TownState) : number
	getRatingPollution: function(entity : Engine.Entity, townState : TownState) : number
	getRatingTraffic: function(entity : Engine.Entity, townState : TownState) : number
	getRatingTrafficAllTowns : function(townStates : {TownState}) : {Engine.Entity : number}
	getRatingHappiness: function(entity : Engine.Entity, townState : TownState) : number
	getRatingCargoDelivery: function(entity : Engine.Entity, townState : TownState) : number
	getRatingDeliveriesLegacy: function(entity : Engine.Entity) : number
	getRatingDeliveries: function(entity : Engine.Entity) : TownUtil.RatingDeliveries
	getGrowthLevelMult: function(entity : Engine.Entity, townState : TownState) : RatingLevel
	getRatingBonuses : function(entity : Engine.Entity, townState : TownState) : number

	getRatingDeliveriesCargo : function(entity : Engine.Entity) : number
	getRatingDeliveriesCargoLandUse : function(entity : Engine.Entity, landUse : LandUseType) : number
	getRatingDeliveriesPassenger : function(entity : Engine.Entity) : number

	getCargoSupplyDemandsLandUse : function(Engine.Entity, LandUseType) : {CargoTypeSupplyDemand}
	getCargoSupplyDemandsLandUseWithResidentialLineUsage : function(townEntity : Engine.Entity, landUse : LandUseType) : {CargoTypeSupplyDemand}
	getCargoSupplyDemands : function(Engine.Entity) : CargoTypeSupplyDemands
	getLandUseCapacities : function(Engine.Entity) : TownCapacities
	getTownCapacityUsages : function(Engine.Entity) : TownCapacityUsages
	getReachability : function(Engine.Entity) : UtilTown.TownReachability
	getTownEmissionDB : function(Engine.Entity) : UtilTown.TownEmission
	getTownEmissionRandomOffsetDB : function(Engine.Entity) : UtilTown.TownEmission
	roundRatingPrecision : function(number) : integer
	getReachabilityRating : function(integer, number) : integer
	getTownCapacityUsageRating : function(UtilTown.TownCapacityUsage, number) : integer
	getCargoTypeSupplyDemandRating : function(CargoTypeSupplyDemand, number) : integer
	findStateIndex : function(TownsState, EntityUtil.EntityAndRevision) : integer
	getTownState : function(TownsState, Engine.Entity) : TownState
	setTownState : function(TownsState, Engine.Entity, TownState) : TownState
	externalGetTownState : function(Engine.Entity) : TownState
	externalGetTownsState : function() : TownsState
	getTrafficSpeedRating : function(Engine.Entity, number) : {number, {integer}}
	-- getStationSamples : function(Engine.Entity) : StationSamples
	-- getStationRating : function(StationSamples, number) : number -- range -1 .. 1
	getItemsAtDestinationPerYear : function(Engine.Entity, CargoTypeId) : integer
	getRatingFromCache : function(TownUtil.Rating, Engine.Entity, TownState) : TownState.CachedRating
	calcAuthorityScore : function(Engine.Entity, TownState) : number
	logAuthorityRatings : function (Engine.Entity, TownState) : number
	calculateProposalImpact : function(ProposalStats.TownProposalStats) : TownProposalImpact
	applyEventDecay : function(TownAuthorityEventFactors, integer, integer, number) : TownAuthorityEventFactors
	applyEventStats : function(TownAuthorityEventFactors, ProposalStats.TownProposalStats) : TownAuthorityEventFactors
	applyMarketingCamaign : function(TownAuthorityEventFactors, params : TownMarketingMetadata.ConstructionDesc) : TownAuthorityEventFactors
	applyItemDelivered : function(TownAuthorityEventFactors, boolean, Engine.Entity) : TownAuthorityEventFactors
	getXpFactor : function(Engine.Entity) : number
	getSeveredMainConnections : function(townEntity : Engine.Entity) : {Engine.Entity}
	getTownEmissionEmitters : function(Engine.Entity, boolean, byLine? :{Engine.Entity : number}) : {EmitterCategory : number}
	getNoiseLandUseTypes : function() : {LandUseType}
	getRatingHappinessFromStats : function(unhappyAndTotal : UtilTown.TownHappinessStats, townState : TownState) : number

	getFactorLevelNumber : function(number) : integer
	getRatingLevel : function(integer) : RatingLevel
	getFactorRatingLevel : function(number) : RatingLevel
	isValidRating : function(Rating, RatingLevel) : boolean
	getRatingSensitivity : function(TownState, ratingName : TownRatingKey) : number

	getTownsToPositions : function() : {Engine.Entity : Vec3f}
	makeGetClosestTownAndDistanceFunction : function() : function(Vec3f) : {Engine.Entity, number}
	makeGetAffectedTownsFunction : function() : function(Vec3f, number) : {Engine.Entity}
	getProposalStats : function(Type.Proposal, Type.ProposalData, boolean) : ProposalStats
	getProposalActions : function(Proposal, data : ProposalData) : TownProposalActions
	getActionAllowed : function(TownState, TownProposalActions.Action) : boolean
	getTownName : function(Engine.Entity) : string
	getTownSize : function(Engine.Entity) : integer
	getSubventionsEnabled : function(Engine.Entity) : boolean
	changeTownAuthorityPenalty : function(TownAuthorityEventFactors, TownAuthorityEventFactors.EventType, number, ?number) : number
	addTownAuthorityPenalties : function(TownAuthorityEventFactors, {TownAuthorityEventFactors.EventType : number})
	recoverReputation : function(TownAuthorityEventFactors, number, {TownAuthorityEventFactors.EventType : number})
	getReputation : function(TownAuthorityEventFactors, ?{TownAuthorityEventFactors.EventType : number}) : number
	getReputationBreakdown : function(TownAuthorityEventFactors, ?{TownAuthorityEventFactors.EventType : number}) : {TownAuthorityEventFactors.EventType : number}

	level2name : function(integer) : string

	getTownForSimEntity : function(simEntity : Engine.Entity, direction : boolean) : Engine.Entity
	isMarketingActive : function(atTimestamp : integer, factors : TownAuthorityEventFactors) : boolean

	--- return input/output cargo types (depending on argument stockListType)
	forEachMatchingStocklist : function(stockList : Engine.Component.StockList,
										callback : function(Engine.Entity, CargoTypeId)) : {CargoTypeId : boolean}

	isCapital : function(townEntity : Engine.Entity) : boolean
end

recordDef = false
