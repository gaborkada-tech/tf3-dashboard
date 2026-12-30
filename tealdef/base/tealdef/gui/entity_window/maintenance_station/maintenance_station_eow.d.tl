recordDef = true

global record MaintenanceStationEow
	record MaintenanceStationEowState
		poolSize : integer
		hasDepot : boolean
		hasLogbook : boolean

		constructionEntity : Engine.Entity
		constructionHasAccount : boolean
		constructionTimeBuilt : integer
		constructionIsModifiable : boolean

		infiniteMoney : boolean
	end
	record MaintenanceStationWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
		state : MaintenanceStationEowState
	end

	MaintenanceStationEowExtensionPoint : ExtensionPoint<MaintenanceStationWidgetPluginParams>



	MaintenanceStationMaintenancePoolPlugin : Recipe<MaintenanceStationEow.MaintenanceStationWidgetPluginParams>

	conditionMaintenanceStationBalance : function(extensionParams : MaintenanceStationEow.MaintenanceStationWidgetPluginParams) : boolean
	MaintenanceStationBalancePlugin : Recipe<MaintenanceStationEow.MaintenanceStationWidgetPluginParams>

	MaintenanceStationVehiclesPlugin : Recipe<MaintenanceStationEow.MaintenanceStationWidgetPluginParams>

	conditionMaintenanceStationStatistics : function (extensionParams : MaintenanceStationEow.MaintenanceStationWidgetPluginParams) : boolean
	MaintenanceStationStatisticsPlugin : Recipe<MaintenanceStationEow.MaintenanceStationWidgetPluginParams>
end

recordDef = false
