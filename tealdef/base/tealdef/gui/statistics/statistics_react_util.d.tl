recordDef = true

global record StatisticsReactUtil
	enum StationGroupType
		"Passenger"
		"Cargo"
		"Mixed"
	end

	record CargoColumnData
		supply: integer
		demand: integer
		coverage: number
		averageQuality: number
	end

	calculateCargoColumnData : function(cargoTypeInfos : {CargoUtil.CargoTypeInfo}) : CargoColumnData
	calculateCargoColumnDataForVehicle : function(vehicleEntity : Engine.Entity) : CargoColumnData
	calculateCargoColumnDataForLine : function(lineEntity : Engine.Entity) : CargoColumnData

	getStationGroupType : function(Engine.Entity) : StationGroupType

	record FilterState
		category : {integer : boolean}
		onlyVisible : boolean
		search : string
		initialSortColumn : {integer, boolean}
		filterCargoCapacity : boolean
		filterPassengerCapacity : boolean
		filterLineProblems : boolean
	end

	createFocusBar : function(children : {TreeNodeId}, focusFilters? : function(), defocusFilter? : function(), iaCompRef? : ReactRefWrap, withoutHint? : boolean) : TreeNodeId
	
	createCarrierCategoryFilter : function({StatisticsRecipeParams.Category}, StatisticsRecipeParams.OnlyVisible,
		oldState : (function() : FilterState), transformState : function(function(FilterState) : FilterState ), focusFilters? : function(), defocusFilter? : function(), iaCompRef? : ReactRefWrap,
		capacityFilter? : StatisticsRecipeParams.CapacityFilter) : TreeNodeId
	createSearchField : function(value : string, set : function(string), focusNode : ReactRefWrap) : TreeNodeId
	createFocusDummyForGamepad : function() : TreeNodeId

	record UserParam
		deleteLineFeedback : function(message : string, mode : string, dialogData : FeedbackListUtil.FeedbackDialogParam, id : number)
		persistingEntity2NotificationRef : ReactRefT<{Engine.Entity : {integer}}>
	end

	compareProblemsLess : function(notificationsState : {Engine.Entity : {integer}}, entity1 : Engine.Entity, entity2 : Engine.Entity) : boolean

	-- get value usable to for sorting (so that number of notifiaction is most significant)
	getProblemsCompareValue : function(notificationsState : {Engine.Entity : {integer}}, entity : Engine.Entity) : { integer, {integer}}

	ProblemsCell : Recipe<Builtin.TableCellParam>

	getCarrierFilterFromCategories : function(allCategories : {StatisticsRecipeParams.Category}, activeCategories : {integer : boolean}) : {Carrier}

	areCarriersContainedInTransportModes : function(transportModes : { TransportMode : boolean }, carriers : { Carrier }) : boolean
end

recordDef = false
