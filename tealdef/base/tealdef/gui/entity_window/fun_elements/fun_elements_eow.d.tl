recordDef = true

global record FunElementsEow
	record FunElementsWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
	end

	FunElementsEowExtensionPoint : ExtensionPoint<FunElementsWidgetPluginParams>

	FunElementsStatePlugin : Recipe<FunElementsWidgetPluginParams>
end

recordDef = false

