recordDef = true

global record VehicleEow

	record StaticVehicleInfoState
		modelIds : {integer}
		maintenanceStates : {number}
		carrier : Carrier
		modifiers : Engine.Component.TransportVehicle.Modifiers
		canTransportPassengers : boolean
		vehicleSpecialization : {string}
	end

	record VehicleEowState
		staticVehicleInfo : StaticVehicleInfoState
	end

	record VehicleWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
		state : VehicleEowState
	end

	VehicleEowExtensionPoint : ExtensionPoint<VehicleWidgetPluginParams>

	NotificationPlugin : Recipe<VehicleWidgetPluginParams>

	VehicleBasicsPlugin : Recipe<VehicleWidgetPluginParams>
	VehicleConditionPlugin : Recipe<VehicleWidgetPluginParams>
	VehicleBalancePlugin : Recipe<VehicleWidgetPluginParams>

	isPlayerOwned : function(VehicleWidgetPluginParams) : boolean
end

recordDef = false
