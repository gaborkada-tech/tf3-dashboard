recordDef = true

global record IndustryEow
	record IndustryEowState
		addProductionRules : boolean
		addBoosters : boolean
		numBoosters : integer
		addWorkplaces : boolean
		editConstructionEntity : Engine.Entity
		cargoTypes : {CargoTypeId : CargoUtil.StockProperties}
		modifiers : {string : integer}
		hadConsumed : boolean
		maxLevel : boolean
		failedExpansion : boolean

		record CargoFlowData
			this : Vec3f
			suppliers : {CargoUtil.CargoFlowData}
			consumers : {CargoUtil.CargoFlowData}
		end
		cargoFlowData : CargoFlowData
	end

	record IndustryWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
		state : IndustryEowState
	end
	IndustryEowExtensionPoint : ExtensionPoint<IndustryWidgetPluginParams>

	NotificationPlugin : Recipe<IndustryWidgetPluginParams>
	
	IndustryProductionRulesPlugin : Recipe<IndustryWidgetPluginParams>
	IndustryBoostersPlugin : Recipe<IndustryWidgetPluginParams>
	IndustryCombinedStockGroupedCountsPlugin : Recipe<IndustryWidgetPluginParams>
	IndustryBalanceChartPlugin : Recipe<IndustryWidgetPluginParams>

	conditionProductionRules : function(params : IndustryEow.IndustryWidgetPluginParams) : boolean
	conditionBoosters : function(params : IndustryEow.IndustryWidgetPluginParams) : boolean
	conditionPlayerOwnedOrNotOwned : function(params : IndustryEow.IndustryWidgetPluginParams) : boolean
end

recordDef = false
