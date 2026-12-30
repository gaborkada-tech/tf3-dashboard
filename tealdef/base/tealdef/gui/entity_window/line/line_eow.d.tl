recordDef = true

global record LineEow
	record LineWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
	end

	LineEowExtensionPoint : ExtensionPoint<LineWidgetPluginParams>


	LineFrequency : Recipe<Engine.Entity>
	LineRate : Recipe<Engine.Entity>

	NotificationPlugin : Recipe<LineWidgetPluginParams>
	
	LineColorPickerPlugin : Recipe<LineWidgetPluginParams>
	LineBasicsPlugin : Recipe<LineWidgetPluginParams>
	LineTransportedGraphPlugin : Recipe<LineWidgetPluginParams>
	LineVehiclesPlugin : Recipe<LineWidgetPluginParams>
	LineIncomeGraphPlugin : Recipe<LineWidgetPluginParams>

	conditionPlayerOwned : function(params : LineEow.LineWidgetPluginParams) : boolean
end

recordDef = false
