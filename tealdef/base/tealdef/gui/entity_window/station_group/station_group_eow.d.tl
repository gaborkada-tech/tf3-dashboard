recordDef = true

global record StationGroupEow
	record StationGroupWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
	end

	StationGroupEowExtensionPoint : ExtensionPoint<StationGroupWidgetPluginParams>
end

recordDef = false

