recordDef = true

global record StatisticsRecipeParams
	enum TabKey
		"Line"
		"Vehicle"
		"Station"
		"Town"
		"Industry"
		"Warehouse"
		"Depot"
	end

	record Category
		imageFile : string
		tooltip : string
		carrier : Carrier
	end

	record CapacityFilter
		cargoTooltip : string
		passengerTooltip : string
	end

	enum OnlyVisible
		"Lines"
		"Vehicles"
		"Depots"
		"Stations"
		"Industries"
		"Towns"
		"Warehouses"
	end

	searchString : string
	filterShowOnlyVisible : boolean
	filterShowCategories : {integer : boolean}
	filterCargoCapacity : boolean
	filterPassengerCapacity : boolean
	initialSortColumn : {integer, boolean}
	onSortColumnChange : function(columnIndex : integer, ascending : boolean)
	filterIaComp : ReactRefWrap
	persistingEntity2NotificationRef : ReactRefT<{Engine.Entity : {integer}}>

	deleteLineFeedback : function(message : string, mode : string, dialogData : FeedbackListUtil.FeedbackDialogParam, id : number)
	declareFilterOnMount : function(categories : {Category}, onlyVisible : OnlyVisible, capacityFilter? : CapacityFilter)
end

global record StatisticsRecipeApi
	getVisualizeLines : function() : {Builtin.Type.LineVisualization}
end

global record Statistics
	record StatisticsEntryPointParam
		gameCtx : GameContext
		statisticsInputActionMapping : {string : StatisticsRecipeParams.TabKey}
		statisticsEnabled : {StatisticsRecipeParams.TabKey : boolean}
	end
	StatisticsEntryPoint : Recipe<StatisticsEntryPointParam>
end

recordDef = false
