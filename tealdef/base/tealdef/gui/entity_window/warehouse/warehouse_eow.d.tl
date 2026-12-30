recordDef = true

global record WarehouseEow
	record WarehouseEowState
		isModifiable : boolean
	end

	record WarehouseWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
		state : WarehouseEowState
	end

	WarehouseStocksPlugin : Recipe<WarehouseEow.WarehouseWidgetPluginParams>
	WarehouseDiagramPlugin : Recipe<WarehouseEow.WarehouseWidgetPluginParams>

	isModifiable : function(WarehouseEow.WarehouseWidgetPluginParams) : boolean

	WarehouseEowExtensionPoint : ExtensionPoint<WarehouseWidgetPluginParams>
end

recordDef = false
