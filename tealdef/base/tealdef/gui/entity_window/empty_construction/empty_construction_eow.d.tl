recordDef = true

global record EmptyConstructionEow
	record EmptyConstructionWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
	end

	EmptyConstructionEowExtensionPoint : ExtensionPoint<EmptyConstructionWidgetPluginParams>

	NotificationPlugin : Recipe<EmptyConstructionWidgetPluginParams>
end

recordDef = false

