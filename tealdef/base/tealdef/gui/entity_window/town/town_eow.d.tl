recordDef = true

global record TownEow
	record TownEowState
		isSandboxMode : boolean
		isMapEditor : boolean
		districtSizesVisible : boolean
	end

	record TownWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
		state : TownEowState
	end
	record TownEditorWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
		state : TownEowState
	end



	record TownChartsParam
		entityId : Engine.Entity
		tabType : TownReactUtil.TownInfoTabType
		chartStepTimer : boolean
		styleClass : string
		showTimeScaleSlider : boolean
		legendOrientation : Builtin.Type.Orientation
	end
	TownCharts : Recipe<TownChartsParam>

	TownEowExtensionPoint : ExtensionPoint<TownWidgetPluginParams>
	TownEowEditorExtensionPoint : ExtensionPoint<TownWidgetPluginParams>

	NotificationPlugin : Recipe<TownWidgetPluginParams>
	TownLevelPlugin : Recipe<TownWidgetPluginParams>

	conditionTownCharts : function(params : TownEow.TownWidgetPluginParams) : boolean
	TownChartsPlugin : Recipe<TownWidgetPluginParams>

	isMapEditor : function(params : TownEow.TownWidgetPluginParams) : boolean
	MapEditorTownSuppliesPlugin : Recipe<TownWidgetPluginParams>

	conditionTownDebugGraph : function(params : TownEow.TownWidgetPluginParams) : boolean
	TownDebugGraphPlugin : Recipe<TownWidgetPluginParams>

	isSandboxMode : function(params : TownEow.TownWidgetPluginParams) : boolean
	TownEditorCargoDemandPlugin : Recipe<TownWidgetPluginParams>
	TownEditorInitialCapacityPlugin : Recipe<TownWidgetPluginParams>
	TownEditorDistributionWeightsPlugin : Recipe<TownWidgetPluginParams>
	TownEditorRatingsSensitivityPlugin : Recipe<TownWidgetPluginParams>
end

recordDef = false
