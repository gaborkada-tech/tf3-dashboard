recordDef = true

global record IndustryUtil
	getPersonCapacityBoostProgress : function(entity : Engine.Entity) : number
	isPersonCapacityBoosted : function(entity : Engine.Entity) : boolean
	getPersonCapacityBoost : function(entity : Engine.Entity) : number

	isEntityBoosted : function(boosterIndex : integer, entity : Engine.Entity, excludePersons? : boolean) : boolean

	record IndustryBoost
		record RuleBoost
			boosted : boolean
			boostFactor : number
		end
		boost : number
		ruleBoosts : {integer : RuleBoost}
	end
	getIndustryBoost : function(Engine.Entity, boolean, ?integer) : IndustryBoost

	record StockListCargoData
		record RuleInputOutputIndex
			ruleIndex : integer
			inputOutputIndex : integer
			onlyOutputFraction : number
		end
		cargoType : CargoTypeId
		rulesData : {RuleInputOutputIndex}
	end
	getStockListInputOutputData : function(Engine.Entity, boolean, boolean, integer) : {StockListCargoData}

	record ProductionData
		cargoTypeId : CargoTypeId
		actual : number
		total : number
	end
	getIndustryProductionData : function(entity : Engine.Entity, input : boolean, booster : boolean, index : integer, isIndustry : boolean) : ProductionData

	record SatellitesNumAndMax
		numSatellites : integer
		maxSatellites : integer
	end
	getSatellitesNumAndMax : function(Engine.Entity) : SatellitesNumAndMax

	record RuleInputOutputCargoParams
		entity : Engine.Entity
		ruleNumber : integer
		isInput : boolean
		index : integer
		isIndustry : boolean
		onlyOneProductionLine : boolean
	end
	record RuleInputOutputData
		plotsInput : boolean
		cargoType : CargoTypeId
		count : integer
		boostFractionOutputText : string
		adjustedIndex : integer
		fraction : number
	end
	createInputOutputData : function(RuleInputOutputCargoParams) : RuleInputOutputData

	getNumCargosOfRule : function(Engine.Entity, integer, boolean) : integer

	getSortedOutputCargoTypes : function(entity : Engine.Entity) : {CargoTypeId}

	calcAnnualShipment : function(entity : Engine.Entity) : integer

	isIndustryConnected : function(entity : Engine.Entity) : boolean

	removeIndustries : function(industriesToRemove : {Engine.Entity}, followupFn : function(success : boolean), doDust : boolean)

	--- return input/output cargo types (depending on argument stockListType)
	forEachMatchingStocklist : function(stockList : Engine.Component.StockList,
										stockListType : StockListType,
										callback : function(Engine.Entity, CargoTypeId)) : {CargoTypeId : boolean}

	getFailedExpansionTriangles : function(proposal : Proposal, collidingSubconstructions : {integer}) : {{Vec2f, Vec2f, Vec2f}}

	forEachTownSupplier : function(townEntity : Engine.Entity, callback : function(Engine.Entity, CargoTypeId))
end

recordDef = false
