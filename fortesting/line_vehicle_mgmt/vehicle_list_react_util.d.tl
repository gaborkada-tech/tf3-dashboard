recordDef = true

global record VehicleListReactUtil
	record VehicleListParams
		vehicles : {Engine.Entity}

		managerRef : ReactRefWrapApiT<VehicleManagerParams, VehicleManagerApi>
		managerActionButtonsRef : ReactRefWrap

		commonParams : CommonActionParams

		onClickSelectLineOrDepot : function(entity : Engine.Entity, isLine : boolean)
		onClickSelectVehicle : function(vehicleEntity : Engine.Entity)
	end

	VehicleList : Recipe<VehicleListParams>
end

recordDef = false
