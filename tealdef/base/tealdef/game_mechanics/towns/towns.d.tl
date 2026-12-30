recordDef = true

global record TownAuthoritySeveredConnection
	penalty : number
	refund : number
	severedTimestamp : integer
end

global record TownProposalImpact
	trees : number
	rocks : number
	terrainModification : number
	demolishedTownBuilding : number
	landscaping : number
end

global record TownAuthorityEventFactors
	enum EventType
		"Unknown"
		"Trees"
		"Rocks"
		"TerrainModification"
		"SeveredConnection"
		"FailedSubsidy"
		"DemolishedTownBuilding"
	end
	score : number -- range 0 .. 1
	marketingInitiatedTimestamp : integer
	marketingParams : TownMarketingMetadata.ConstructionDesc
	itemDelivery : number -- range 0 .. 1
	numItemsDelivered : integer
	averageItemsDelivered : number
	onTimeItemDelivery : number -- range 0 .. 1
	reasonToPenalty : {EventType : number}
end

global record TownConstructionBoni
	xpIncrease : number
	trafficRatingIncrease : number
	reputationRecoveryBoost : number
end

global enum TownRatingsSensitivityConfigName
	"SensitivityUrbanCare"
	"SensitivityTrafficCongestion"
	"SensitivityPeopleHappiness"
	"SensitivityCargoDelivery"
	"SensitivityNoise"
	"SensitivityPollution"
end

global type TownRatingsSensitivityConfig = {TownRatingsSensitivityConfigName : integer}

global record TownState 
	townEntity : EntityUtil.EntityAndRevision
	sizeFactors : {number}
	authorityScore : number
	deliveryRating : RatingLevel
	constructionBoni : TownConstructionBoni
	eventFactors : TownAuthorityEventFactors
	lastApplyTime : integer
	record CachedRating 
		value : number
		critical : boolean
	end
	cachedRatings : {string : CachedRating}
	ratingSensitivity : {string : number}
end

global record TownsState 
	townStates : {TownState}
	version : integer
end

global record CargoTypeSupplyDemand
	cargoTypeId : CargoTypeId
	supply : integer
	demand : integer
end

global record CargoTypeSupplyDemands
	residential : {CargoTypeSupplyDemand}
	commercial : {CargoTypeSupplyDemand}
	industrial : {CargoTypeSupplyDemand}
end

global record TownCapacities
	residential : integer
	commercial : integer
	industrial : integer
end

global record TownCapacityUsages
	residential : UtilTown.TownCapacityUsage
	commercial : UtilTown.TownCapacityUsage
	industrial : UtilTown.TownCapacityUsage
end

global record GrowthSummand
	label : string
	value : integer
end

global record LandUseGrowth
	summands : {GrowthSummand}
end

global enum RatingLevel 
	"VeryPoor"
	"Poor"
	"Mediocre"
	"Good"
	"VeryGood"
	"Excellent"
end

global record StationSamples
	loaded : integer
	lost : integer
end

global record ProposalStats
	record TownProposalStats
		record Building
			plotSize : integer
			level : integer
		end
		record TerrainMod
			brushVolumeAdded : number
			brushVolumeRemoved : number
			terrainAlignmentVolumeAdded : number
			terrainAlignmentVolumeRemoved : number
		end
		addedTrees : number
		removedTrees : number
		addedRocks : number
		removedRocks : number
		removedBuildings : {Building}
		fractionDistrictRemoved : number
		terrainMod : TerrainMod
		tunnelVolumeAdded : number
	end

	townStats : {Engine.Entity : TownProposalStats}
end


global record TownProposalActions
	enum Action
		"BuildStation"
		"DestroyBuilding"
		"BuildAirport"
	end

	townActions : {Engine.Entity : {Action}}
end

global record TownLegacyUtil
	currentVersion : integer
	updateLegacyState : function(townsState : TownsState)
end

recordDef = false
