recordDef = true

global record VehicleStoreWindow
	enum LayoutStyle
		"Table"
		"TwoPaneSplit"
	end

	record MuAndId
		multipleUnit : boolean
		id : integer
	end

	record VehiclesStaticData
		repId2elementStatic : {integer : VehicleStoreUtil.ElementStatic}
		variantGroup2muAndVariants : {string : {MuAndId}}
	end

	record VehicleStoreEventParam
		title : string
		vehicleEntities : {Engine.Entity}
		depot : Engine.Entity
		carrier : Carrier
		transportModes : {TransportMode : boolean}
		filterTags : {string}

		openedFromEOW : boolean

		getFirstStopToSendTo : function(
			vehicleToSendToLine : Engine.Entity,
			lineToSendTo : Engine.Entity
		) : integer
		onLocate : function()
		onClose : function()
		buyCallback : function(resultEntities : {{Engine.Entity, Engine.Revision}})
	end

	record VehicleStoreWindowParam
		gameCtx : GameContext

		layoutStyleRef : ReactRefT<VehicleStoreWindow.LayoutStyle>

		vehiclesStaticData : VehiclesStaticData
		colorChooserColorsStaticData : {Vec3f}

		title : string
		vehicleEntities : {Engine.Entity}
		depot : Engine.Entity
		carrier : Carrier
		transportModes : {TransportMode : boolean}
		filterTags : {string}

		vehicleStoreMode : VehicleStore.VehicleStoreMode
		locateVisible : boolean
		openedFromEOW : boolean

		getFirstStopToSendTo : function(
			vehicleToSendToLine : Engine.Entity,
			lineToSendTo : Engine.Entity
		) : integer
		onLocate : function()
		onClose : function()
		onAccepted : function({VehicleReactUtil.VehicleChange})
		buyCallback : function(resultEntities : {{Engine.Entity, Engine.Revision}})
	end

	record VehicleStoreEntryPointParam
		gameCtx : GameContext
	end

	VehicleStoreEntryPoint : Recipe<VehicleStoreEntryPointParam>
	VehicleStoreWindow : Recipe<VehicleStoreWindowParam>
end

recordDef = false
