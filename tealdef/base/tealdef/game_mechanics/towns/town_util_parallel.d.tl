recordDef = true

global record TownUtilParallel
	record GetCargoSupplyDemandsLandUseParam
		townEntity : Engine.Entity
		landUse : LandUseType
	end
	getCargoSupplyDemandsLandUseWithResidentialLineUsage : function(param : GetCargoSupplyDemandsLandUseParam) : {CargoTypeSupplyDemand}

	record DeliveriesState
		suppliesRating : RatingLevel
		passengerRating : integer
		noPassengers : boolean
		cargoRatingResidential : integer
		noCargoResidential : boolean
		cargoRatingIndustrial : integer
		noCargoIndustrial : boolean
		cargoRatingCommercial : integer
		noCargoCommercial : boolean
	end
	getDeliveriesState : function(townEntity : Engine.Entity) : DeliveriesState

	record TrafficWidgetState
		ratingLevel : RatingLevel
		streetsPerLevel : {integer}
	end
	getTrafficWidgetState : function(townEntity : Engine.Entity) : TrafficWidgetState

	record HappinessWidgetState
		stats : UtilTown.TownHappinessStats
	end
	getHappinessWidgetState : function(townEntity : Engine.Entity) : HappinessWidgetState

	record NoisePollutionWidgetStateParam
		townEntity : Engine.Entity
		pollution : boolean
		byLine : boolean
		maxLines : integer
	end
	record NoisePollutionWidgetState
		-- pollutionRating : integer
		emissionRatingLevel : RatingLevel
		emissionPerSource : {{TownUtil.EmitterCategory, integer}}
		emissionPerLine : {{Engine.Entity, integer}}
	end
	getNoisePollutionWidgetState : function(params : TownUtilParallel.NoisePollutionWidgetStateParam) : TownUtilParallel.NoisePollutionWidgetState

	record DeliveryTimeWidgetState
		cargoDeliveryRating : integer
		level : RatingLevel
		record LineStats
			entity : Engine.Entity
			cargoTypes : {CargoTypeId}
			total : integer
			late : integer
		end
		lineStats : {LineStats}
	end
	getDeliveryTimeWidgetState : function(townEntity : Engine.Entity) : DeliveryTimeWidgetState



	record GetRatingParam
		townEntity : Engine.Entity
		extraParam : any
	end
	getRatingUrbanCare : function(param : GetRatingParam) : RatingLevel
	getRatingTraffic: function(param : GetRatingParam) : RatingLevel
	getRatingHappiness: function(param : GetRatingParam) : RatingLevel
	getRatingCargoDelivery: function(param : GetRatingParam) : RatingLevel
	getRatingNoise: function(param : GetRatingParam) : RatingLevel
	getRatingPollution: function(param : GetRatingParam) : RatingLevel

	getRatingBonuses : function(param : TownUtilParallel.GetRatingParam) : RatingLevel
	getRatingDeliveries: function(param : TownUtilParallel.GetRatingParam) : RatingLevel

	record TownDistrictCountsState
		numResidential : integer
		numCommercial : integer
		numIndustrial : integer
	end
	getTownDistrictCountsState : function(townEntity : Engine.Entity) : TownDistrictCountsState

	record TownLevelWidgetState
		experience : integer
		growthFactor : number
		growthLevel : RatingLevel
	end
	getTownLevelWidgetState : function(townEntity : Engine.Entity) : TownLevelWidgetState

	-- note: Can't use UtilTown.TownCapacityUsage because useFn() cannot return userdata
	record TownCapacityUsage
		used : integer
		capacity : integer
	end
	record TownCapacityUsages
		residential : TownCapacityUsage
		commercial : TownCapacityUsage
		industrial : TownCapacityUsage
	end
	getTownCapacityUsages : function(Engine.Entity) : TownCapacityUsages

end

recordDef = false
