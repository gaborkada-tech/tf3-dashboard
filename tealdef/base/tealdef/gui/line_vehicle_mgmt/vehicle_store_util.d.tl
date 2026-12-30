recordDef = true

global record VehicleStoreUtil
	record Vehicle
		tv : ModelMetadata.TransportVehicle

		landVehicle : ModelMetadata.LandVehicle
		waterVehicle : ModelMetadata.WaterVehicle
		airVehicle : ModelMetadata.AirVehicle
		cost : ModelMetadata.Cost
		maintenance : ModelMetadata.Maintenance
		emissions : ModelMetadata.Emissions
		desc : ModelMetadata.Description
		availability : ModelMetadata.Availability

		length : number
		maintenanceState : number
	end

	record VehicleData
		allCargoTypes : {CargoTypeId : integer}
		cargoClasses : { string }
		engines : {VehicleEngineType : boolean}

		variantGroup : string
		anyCargo : boolean
		passengers : boolean
		isReversible : boolean
		isLightrail : boolean

		speed : number
		speedAdjusted : number
		maxIndividualSpeed : number

		noise : number
		noiseAdjusted : number
		pollution : number
		pollutionAdjusted : number
		comfortFactor : number
		comfortFactorAdjusted : number
		runningCosts : number
		runningCostsAdjusted : number

		numCompartments : integer
		loadingSpeed : number
		weight : number
		weightMaxPayload : number
		length : number
		totalCapacity : integer
		totalCapacityPassengers : integer
		totalCapacityCargo : integer
		price : integer

		tractiveEffort : number
		thrust : number
		thrustAdjusted : number
		rollingFriction : number
		power : number
		powerAdjusted : number

		yearFrom : integer
		yearTo : integer

		noCblendMask : boolean
	end

	record ElementDynamic
		ranges : VehicleUtil.Ranges
		sortKey : any
		variantCountFiltered : integer
	end

	record ElementStatic
		repId : integer
		multipleUnit : boolean
		name : string
		names : {string}
		icons : {string}
		iconsBlend : {string}
		iconOrientations : {boolean}
		vehicleData : VehicleStoreUtil.VehicleData
		engineKey : integer
		path : string
		variantCount : integer
		isVariant : boolean
		variantGroupOnly : boolean
		carriersMap : {Carrier : boolean}
		transportModes : {TransportMode : boolean}
		engineTypes : {VehicleEngineType : boolean}
		hasEngine : boolean
		filterTags : {string}
	end

	record Element
		dynamic : ElementDynamic
		static : ElementStatic
	end

	record FilterParams
		year : integer
		anyCargoFilterSet : boolean
		passengerCargoTypeId : integer
	end
	
	record VehicleNameAndIcon
		name : string
		names : {string}
		icons : {string}
		iconsBlend : {string}
		iconOrientations : {boolean}
		largeIcon : string
	end


	enum EngineType
		"Steam"
		"Diesel"
		"Electric"
	end

	record EngineToggleParam
		type : EngineType
		modes : { EngineType : boolean }
		setModes : function({ EngineType : boolean })
	end

	record SizeFilterParam
		showFilters : boolean
		filter : VehicleStore.VehicleBrowserFilter
		setFilterSort : function(
			newFilter : VehicleStore.VehicleBrowserFilter,
			newSort : VehicleStore.VehicleBrowserSort,
			forceUpdate : boolean
		)
		transportModes : { TransportMode : boolean }
	end

	record CargoTypesParam
		filter : VehicleStore.VehicleBrowserFilter
		setFilterSort : function(
			newFilter : VehicleStore.VehicleBrowserFilter,
			newSort : VehicleStore.VehicleBrowserSort,
			forceUpdate : boolean
		)
		allCargo : { CargoTypeId : boolean }
	end

	record LightRailFilterParam
		showFilters : boolean
		filter : VehicleStore.VehicleBrowserFilter
		setFilterSort : function(
			newFilter : VehicleStore.VehicleBrowserFilter,
			newSort : VehicleStore.VehicleBrowserSort,
			forceUpdate : boolean
		)
		transportModes : { TransportMode : boolean }
	end

	record TransportModesAndCarrier
		transportModes : { TransportMode : boolean }
		carrier : Carrier
	end


	makeSingleVehicle : function(model : Model) : Vehicle
	makeMultipleVehicles :function(mu : MultipleUnit) : {Vehicle}
	makeMultipleVehiclesFromParts : function(configs : {{TransportVehiclePart}}) : {Vehicle}
	collectVehicleData : function(
		vehicles : {Vehicle},
		modifiers? : Engine.Component.TransportVehicle.Modifiers
	) : VehicleData
	goodnessToTextString : function(value : number) : string
	getRangesFromData : function(
		vehicleData : VehicleData,
		carrier : Carrier,
		year : integer
	) : VehicleUtil.Ranges
	getPrimaryBucket : function(elem : ElementStatic) : integer
	vehicleFilter: function(
		elemStatic : VehicleStoreUtil.ElementStatic,
		filterParams : FilterParams,
		filter : VehicleStore.VehicleBrowserFilter
	) : boolean
	showCargoFilters : function(VehicleStore.VehicleBrowserFilter) : boolean
	acceptsMultiVehicle : function(carrier : Carrier) : boolean
	makeVehicleData : function(repId : integer, multipleUnit : boolean) : VehicleData
	getVehicleNameAndIcons : function(
		repId : integer,
		multipleUnit : boolean,
		small : boolean
	) : VehicleNameAndIcon
	makeVehicleProgressBarRow : function(
		progressBarIcon : string,
		tooltip : string,
		percentage : number,
		progressBarText : string,
		comparisonPercentage? : number,
		isSortedProperty? : boolean
	) : TreeNodeId
	makeVehiclePropertyRow : function(
		tooltip : string,
		text : string,
		propertyIcon : string,
		percentage : number,
		comparisonPercentage? : number,
		higherIsBetter? : boolean,
		isSortedProperty? : boolean
	) : TreeNodeId
	makeVehiclePropertyPlaceholder : function() : TreeNodeId
	handleRailCarrier : function(
		vehicleBrowserFilter : VehicleStore.VehicleBrowserFilter,
		id2index : {string : integer},
		index : integer
	) : VehicleStore.VehicleBrowserFilter
	handleTramCarrier : function(
		vehicleBrowserFilter : VehicleStore.VehicleBrowserFilter,
		id2index : {string : integer},
		index : integer
	) : VehicleStore.VehicleBrowserFilter
	handleDefaultCarrier : function(
		vehicleBrowserFilter : VehicleStore.VehicleBrowserFilter
	) : VehicleStore.VehicleBrowserFilter
	getTransportModeMapForVehicles : function(vehicleEntities : {Engine.Entity}) : {TransportMode : boolean}


	depotMatchesVehicleFilterTags : function(depotFilterTags : {string}, vehicleFilterTags : {string}) : boolean
	depotMatchesVehicleTransportModes : function(depotTransportModes : {TransportMode : boolean}, vehicleTransportModes : {TransportMode : boolean}) : boolean

	getVehicleFilterTags : function(vehicleEntities : {Engine.Entity}) : {string}
	getDepotFilterTags : function(depotEntity : Engine.Entity) : {string}

	EngineToggle : Recipe<EngineToggleParam>
	SizeFilter : Recipe<SizeFilterParam>
	CargoTypes : Recipe<CargoTypesParam>
	LightRailFilter : Recipe<LightRailFilterParam>
end

recordDef = false
