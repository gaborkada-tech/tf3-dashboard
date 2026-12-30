recordDef = true

global record TownBuildingEow
	record TownBuildingWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
	end

	TownBuildingEowExtensionPoint : ExtensionPoint<TownBuildingWidgetPluginParams>
end

recordDef = false

