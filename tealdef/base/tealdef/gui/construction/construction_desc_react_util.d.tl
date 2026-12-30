recordDef = true

global record ConstructionDescReactUtil
	record CargoAndAmount
		cargoType : integer
		amount : integer
	end

	record MinMax
		min : number
		max : number
		range : number
	end
	record Effect
		type : string
		value : number
		carrier : string
	end
	record Numbers
		companyRank : MinMax
		xpIncrease : MinMax
		trafficRatingIncrease : MinMax
		reputationRecoveryBoost : MinMax
		noise : MinMax
		pollution : MinMax
		noiseModifier : MinMax
		pollutionModifier : MinMax
		maxSpeedModifier : MinMax
		speedLimit : MinMax
		numLanes : MinMax
		numAvailable : integer
		capacityPassenger : MinMax
		comfortFactor : MinMax
		effects : {Effect}
		cost : MinMax
		maintenanceCost : MinMax
		maintenanceCapacity : MinMax
		costPerKm : boolean
		cargoCosts : { ConstructionDescReactUtil.CargoAndAmount }
		depotCapacity : MinMax

		permitKey : ResName
		perkCategory : CompanyMetadata.ConstructionDesc.PerkCategory
		cooldownInSeconds : number
	end

	enum LayoutType
		"TopLeft"
		"TopRight"
		"BottomLeft"
		"BottomRight"
		"BelowImageLeft"
		"BelowImageRight"
	end

	record FormatNumberDesc
		icon : string
		text : string
		singleLine : boolean
		attributeBubbleStyle : string
		textFirst : boolean
		layoutType : LayoutType
	end

	getAttributesFromConstructionResult : function(updateFnResult1 : ConstructionResult) : {string : {number, number, {string}}}

	-- cache may be nil. Is only required for getting the number available permits.
	collectNumbers : function(metadata : ConstructionDescMetadata, definition : ConstructionDefinition, cache: ConstructionReactUtil.ItemDisableCache, attributes : {string : {number, number, {string}}}) : Numbers
	formatNumbers : function(numbers : Numbers) : {{FormatNumberDesc}}

	record ConstructionInfoNumberListParam
		line : {FormatNumberDesc}
		vertical : boolean
		useTitleFont : boolean
	end
	ConstructionInfoNumberList : Recipe<ConstructionInfoNumberListParam>

	record DepotHudIconsConfigParams
		depotType : ConstructionActionHudIconConstructionType
	end
	record StationHudIconsConfigParams
		cargo : boolean
		rail : boolean
	end

	getDepotHudIconsConfig : function(capturedParams : ConstructionDescReactUtil.DepotHudIconsConfigParams) : ConstructionActionHudIcons
	getStationHudIconsConfig : function(capturedParams : ConstructionDescReactUtil.StationHudIconsConfigParams) : ConstructionActionHudIcons
	getStreetBuilderHudIconsConfig : function() : ConstructionActionHudIcons
	getTrackBuilderHudIconsConfig : function() : ConstructionActionHudIcons
	getLandmarkConstructionHudIconsConfig : function() : ConstructionActionHudIcons
	getDefaultHudIconsConfig : function() : ConstructionActionHudIcons

	formatEffectPercentage : function(value : number) : string
	vehicleEffectMoreIsBetter : function(effectType : string) : boolean
	getVehicleEffectName : function(effect : string, carrier : string) : string
end


recordDef = false
