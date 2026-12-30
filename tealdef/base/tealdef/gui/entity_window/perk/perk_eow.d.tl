recordDef = true

global record PerkEow
	record PerkEowState
		personCapacityEntity : Engine.Entity
		stockListEntity : Engine.Entity
		hasStockListWithRules : boolean
		boosted : boolean
		isHeadquarters : boolean
		cargoTypes : {CargoTypeId : CargoUtil.StockProperties}
		noise : integer
		pollution : integer
	end
	record PerkWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
		state : PerkEowState
	end

	PerkEowExtensionPoint : ExtensionPoint<PerkWidgetPluginParams>

	PerkBasicsPlugin : Recipe<PerkWidgetPluginParams>
	PerkCombinedStocksPlugin : Recipe<PerkWidgetPluginParams>
	PerkBoosterPlugin : Recipe<PerkWidgetPluginParams>
	PerkPersonCapacityPlugin : Recipe<PerkWidgetPluginParams>
	PerkMaintenanceBarPlugin : Recipe<PerkWidgetPluginParams>

	conditionPerkEmission : function(params : PerkEow.PerkWidgetPluginParams) : boolean
	conditionPerkProductionRule : function(params : PerkEow.PerkWidgetPluginParams) : boolean
	hasStockListEntity : function(params : PerkEow.PerkWidgetPluginParams) : boolean
	hasPersonCapacityAndStockListEntity : function(params : PerkEow.PerkWidgetPluginParams) : boolean
	hasPersonCapacityButNotStockListEntity : function(params : PerkEow.PerkWidgetPluginParams) : boolean

	NotificationPlugin : Recipe<PerkWidgetPluginParams>
end

recordDef = false
