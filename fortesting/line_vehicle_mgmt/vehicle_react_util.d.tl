recordDef = true

global record VehicleReactUtil

	record VehicleImageParams
		vehicleEntity : Engine.Entity
		vehicleIndex : integer
	end

	record VehicleIconData
		fileName : string
		cblendFileName : string
		name : string
		flippedHorizontally : boolean
		color : Vec3f
		tooltipOverride : string
	end

	record VehicleWidgetParams
		vehicleEntities : {Engine.Entity}
		onClick : function()
		class : string
		blinking : boolean
		tooltipOverride : string
	end

	record MaintenanceSelectorParams
		onClose : function()
		vehicles : {EntityUtil.EntityAndRevision}
		onlySlider : boolean
	end

	record VehicleChange
		vehicleEntity : Engine.Entity
		config : TransportVehicleConfig
	end

	makeVehicleIconData : function(VehicleImageParams) : VehicleIconData
	ConditionTextView : Recipe<Engine.Entity>
	ConditionIcon : Recipe<Engine.Entity>
	VehicleImage : Recipe<VehicleIconData>
	VehicleWidget : Recipe<VehicleWidgetParams>
	getVehicleIconType : function(Engine.Entity) : VehicleIconType
	getVehicleIconPathBig : function(Engine.Entity) : string

	HandleVehicleChanges : function(
		changes : {VehicleReactUtil.VehicleChange},
		protectedEntities : {Engine.Entity : GameContext.Filters.ProtectionConfig|boolean},
		getLineAndDepot : function(vehicleEntity : Engine.Entity) : {Engine.Entity, Engine.Entity},
		getFirstStopToSendTo : function(
			vehicleToSendToLine : Engine.Entity,
			lineToSendTo : Engine.Entity
		) : integer,
		onBuy : function(resultEntities : {{Engine.Entity, Engine.Revision}}),
		onFail? : function(reason : string)
	)

	record VehicleBalanceParams
		entity : Engine.Entity
		stepTimer : boolean
	end
	VehicleBalance : Recipe<VehicleBalanceParams>
end

recordDef = false
