recordDef = true

global record VehicleStoreTableRecipeParams
	filteredVectorState : ReactStateT<{VehicleStoreUtil.Element}> -- variants are mixed in when in table layout

	filter : VehicleStore.VehicleBrowserFilter
	vehicleStoreMode : VehicleStore.VehicleStoreMode

	setFilterSort : function(
		newFilter : VehicleStore.VehicleBrowserFilter,
		newSort : VehicleStore.VehicleBrowserSort,
		forceUpdate : boolean
	)

	cartRef : ReactRefWrapApi0<VehicleStore.VehicleCartApi>
end

recordDef = false
