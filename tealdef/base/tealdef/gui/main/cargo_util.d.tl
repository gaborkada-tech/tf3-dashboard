recordDef = true

global record CargoUtil
	getCargoTypesCount : function(producedOnly : boolean) : integer -- producedOnly: only current types in game if true, all available from rep if false
	getMaxCaroTypeId : function() : integer
	getPassengerCargoTypeId : function() : CargoTypeId

	record StockConfig
		ids : {StockId}
		stored : integer
		capacity : integer
		cargoTypesSorted : {CargoTypeId}
		allCargoTypes : boolean
		tendency : integer
		stockType : StockListType
		quality : integer
		numSpoiled : integer
		canPinCargoType : boolean
		pinnedCargoType : boolean
	end
	calculateStockConfigs : function(entity : Engine.Entity, max? : integer, calculateQuality? : boolean, 
		sortByType? : boolean, showEmpty? : boolean, groupStocks? : boolean, producedOnly? : boolean) : {CargoUtil.StockConfig}, integer, boolean
	sortConfigsByStockType : function({CargoUtil.StockConfig}, boolean) : {CargoUtil.StockConfig} -- input-, output-, storage stock

	record StockCargoCount
		cargoType : CargoTypeId
		count : integer
		spoiledCount : integer
		tendency : integer
		quality : number
	end
	-- entity: id of entity holding the according stock, eg. industry, warehouse...
	-- sortByCargoType: [optional] if true, we sort by cargo type otherwise by cargo count, default is false
	-- stock ids: [optional] must be stocks of given industry/warehouse entity,
	--            if given count is calculated only for those, otherwise for all stocks of given industry/warehouse
	-- calculateQuality : [optional] if true, quality is calculated
	calculateStockCargoCount : function(Engine.Entity, ?boolean, ?{StockId}, ?boolean) : {StockCargoCount}

	record VehicleCargo
		cargoType : CargoTypeId
		capacity : integer
		vehicleEntities : {Engine.Entity}
		fill : integer
		hasGoodCargo : boolean
		hasBadCargo : boolean
	end
	calculateSortedVehicleCargoInfo : function(Engine.Entity, calculateQuality? : boolean) : {VehicleCargo}

	-- get value usable to for sorting (so that cargoType is most significant)
	calculateSortedVehicleCargoInfoCompareValue : function(Engine.Entity) : {{CargoTypeId, integer, integer}}

	calculateSortedLineCargoInfo : function(lineEntity : Engine.Entity, calculateQuality? : boolean) : {CargoUtil.VehicleCargo}
	calculateSortedLineCargoInfoCompareValue : function(lineEntity : Engine.Entity) : {{CargoTypeId, integer, integer}}
	hasLineVehicleWithCapacity : function(lineEntity : Engine.Entity, cargoTypeId : CargoTypeId) : boolean

	calculateVehicleCargoFill : function({Engine.Entity}, integer) : integer

	enum CargoListSortOrder
		"CAPACITY"
		"COUNT"
		"ID"
	end

	record CargoLocationParams
		vehicleEntity : Engine.Entity

		stockListOwnerEntity : Engine.Entity

		lineEntity : Engine.Entity
		stopIndex1 : integer

		getTendency : boolean
		showEmpty : boolean

		extraCapacity : {CargoTypeId : integer}
	end

	record CargoStopParams
		lineEntity : Engine.Entity
		stopIndex1 : integer

		getTendency : boolean
		showEmpty : boolean
	end

	record CargoTypeInfo
		cargoType : CargoTypeId
		cargoTypes : {CargoTypeId}
		capacity : integer
		count : integer
		tendency : integer
		spoiledCount : integer
		averageQuality : number
		loadSpeedModifiers :  Engine.Component.TransportVehicle.LoadSpeedModifiers
		loadState : Engine.Component.TransportVehicle.LoadState
		gameSpeed : number
	end

	record VehicleUnsetCapacities
		multiTypes : {CargoUtil.CargoTypeInfo}
		singleCapacities : {CargoTypeId : integer}
	end

	getSortedProducedCargoTypes : function(
		locationParams : CargoLocationParams,
		sortOrder : CargoListSortOrder,
		passengersFirst? : boolean,
		cargoTypeFilter? : (function(CargoTypeId) : boolean),
		allLineCapacities? : boolean
	) : {CargoTypeId}
	getConfiguredStopCargoTypes : function(
		stopParams : CargoStopParams,
		passengersFirst? : boolean
	) : {CargoTypeId}
	getNumberOfCargoInStock : function(stockListOwnerEntity : Engine.Entity) : integer
	getCargoTypeInfo : function(CargoTypeId, CargoLocationParams) : CargoTypeInfo
	getSpecializationClasses : function(stockListEntity : Engine.Entity) : {string}

	getCargoClassesOfType : function(CargoTypeId) : {CargoClassId}

	getWarehouseCountIndicatorTexture : function(integer) : string
	getCargoColorById : function(CargoTypeId) : Vec4f
	getCargoColorByType : function(string) : Vec4f
	getCargoIconById : function(CargoTypeId) : string
	getCargoIconByType : function(string) : string
	getCargoClassIconById : function(CargoClassId) : string
	getMixedCargoIcon : function() : string
	getPassengerCargoIcon : function() : string
	getCargoNameById : function(CargoTypeId) : string
	getCargoNameByType : function(string) : string

	getStockListEntityFromOwner : function(stockListOwnerEntity : Engine.Entity) : Engine.Entity

	getInputOutputStocksForStation : function(stationEntity : Engine.Entity, skipStorage? : boolean) 
		: {CargoTypeId : boolean} , integer, {CargoTypeId : boolean}, integer
	getInputOutputStocksForStockList : function(stationEntity : Engine.Entity, skipStorage? : boolean) 
		: {CargoTypeId : boolean} , integer, {CargoTypeId : boolean}, integer

	record StockProperties
		booster : boolean
		input : boolean
		output : boolean
	end
	getCargoTypesForStockList : function(stationEntity : Engine.Entity) : {CargoTypeId : CargoUtil.StockProperties}

	getVehicleUnsetCapacities : function(vehicleEntity : Engine.Entity) : CargoUtil.VehicleUnsetCapacities

	record CargoFlowData
		position : Vec3f
		cargoType : CargoTypeId
		cargoCount : integer
	end

	getCargoFlowCount : function(entityFrom : Engine.Entity, entityTo : Engine.Entity, cargoType : CargoTypeId, toIsTown : boolean) : integer
end

recordDef = false
