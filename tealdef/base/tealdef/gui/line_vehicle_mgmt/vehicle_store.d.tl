recordDef = true

global record VehicleStore
	enum VehicleStoreMode
		"Buy"
		"Modify"
		"Replace"
	end

	record CanBuy
		canBuy : boolean
		missionError : string
		totalPrice : integer
	end

	record VehicleBrowserFilter
		text : string
		transportModes : {TransportMode : boolean}
		carrier : Carrier
		cargoFilters : {CargoTypeId : boolean}
		engines : {VehicleEngineType | string : boolean}
		multipleUnits : boolean
		onlyMultipleUnits : boolean
		onlyLightrail : boolean
		singleVehicles : boolean
		filterTags : {string}

		withEngine : boolean
		withCapacity : boolean
		withPassengerCapacity : boolean
		withCargoCapacity : boolean

		vehicleFilter : GameContext.Filters.VehicleFilter
	end

	record VehicleBrowserSort
		enum VehicleBrowserSortMode
			"Alphabetical"
			"Speed"
			"Capacity"
			"Cost"
			"RunningCosts"
			"Noise"
			"Pollution"
			"Comfort"
			"Power"
			"Thrust"
			"Weight"
			"Length"
			"LoadingSpeed"
			"YearFrom"
		end
		mode : VehicleBrowserSortMode
		ascending : boolean
		groupTypes : boolean
	end

	record CartInfo
		amount : integer
		totalPrice : integer
		refund : integer
		notEnoughMoney : boolean
		viable : boolean
		missionError : string
	end

	record VehicleCartApi
		getVehiclesFromCart : function(index? : integer) : {{TransportVehiclePart}}
		selectVehicleForBuying : function(modelId : integer, muFileName : string, color : Vec3f)
		canBuyVehicle : function(modelId : integer, amount : integer) : CanBuy
		addVehicleToCart : function(
			modelId : integer,
			multipleUnit : boolean,
			multipleUnitFileName : string,
			color : Vec3f,
			buyImmediately : boolean,
			amount : integer
		)
		getReplaceAmount : function() : integer
		getCartInfo : function(canBuy : VehicleStore.CanBuy) : VehicleStore.CartInfo
	end
end

recordDef = false
