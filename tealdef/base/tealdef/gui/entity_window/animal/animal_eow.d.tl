recordDef = true

global record AnimalEow
	record AnimalWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
	end

	AnimalEowExtensionPoint : ExtensionPoint<AnimalWidgetPluginParams>

	AnimalStatePlugin : Recipe<AnimalWidgetPluginParams>
	conditionAnimalStatePlugin : function(AnimalWidgetPluginParams) : boolean
end

recordDef = false
