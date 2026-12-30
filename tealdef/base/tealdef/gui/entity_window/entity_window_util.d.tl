recordDef = true

global type PopoverReactUtil

global record EntityWindowUtil
	record StockCountsWidgetParams
		entityId : Engine.Entity
		width : integer
		iconWidth : integer
		maxIcons : integer
		groupStocks : boolean
		addDiscardCargoButtons : boolean
		addButtonsToSetStockCargoType : boolean
		sortByType : boolean
	end

	enum DiagramType
		"logbook"
		"logbookDiff"
		"account"
	end
	record DiagramParams
		entityId : Engine.Entity
		logNames : {string}
		labels : {string}
		colors : {Vec4f}
		types : {Builtin.SeriesParam.Type}
		styleClass : string
		chartType : DiagramType
		yMin : number
		yMax : number
		yAxisLabelFormatter : function(number) : string
		showTimeScaleSlider : boolean
		showLegend : boolean
		initialNumYearsToDisplay : integer
		minNumYearsToDisplay : integer
		maxNumYearsToDisplay : integer
		legendOrientation : Builtin.Type.Orientation
		yStepScale : number
		currentValueFns : {function() : number}
		focusSlider : boolean
	end

	record ActionBarButton
		enum Sound
			"Buy"
			"SendToDepot"
			"Sell"
		end

		isSpacer : boolean
		icon : string
		description : string
		onClick : function()
		tag : string
		customItem : TreeNodeId
		sound : Sound

		toggleButton : boolean
		onValueChange : function(boolean)
		value : boolean
	end
	
	record ActionButtonBarParams
		primaryButtons : {ActionBarButton}
		secondaryButtons : {ActionBarButton}
		nextUpFocusRef : ReactRefWrap
	end

	record EntityWindowButtonParams 
		tooltip : string
		icon : string
		onClick : function()
	end

	record WorkplacesProgressBarWidgetParams
		entityId : Engine.Entity
		progressBarThresholds : {number}
	end

	record SimPersonDestinationButtonParams
		simPersonEntityId : Engine.Entity
		destinationIndex : integer -- Note: this is a LandUseType
		addIconIfMissing : boolean
	end

	record InhabitantsTableParam
		landmark : boolean
		headquarters : boolean
		personCapacityEntityId : Engine.Entity
	end

	record WorkersTableParam
		personCapacityEntityId : Engine.Entity
	end

	record DestinationIconParams
		destinationIndex : integer
		iconClass : string
		tooltipOverride : string
	end

	record PassengerWidgetParams
		vehicleEntity : Engine.Entity
	end

	record VehicleTableColumn
		name : string
		recipe : Recipe<Builtin.TableCellParam>
		sortOrder : function(Engine.Entity, Engine.Entity) : boolean
		headerStyleClass : string
		weight : number
	end

	record VehicleTableParams
		entityId : Engine.Entity
		getVehicleEntities : function(Engine.Entity) : {Engine.Entity}
		columns : {VehicleTableColumn}
	end

	VehicleCell : Recipe<Builtin.TableCellParam>

	VehicleTable : Recipe<VehicleTableParams>

	record VehicleConditionParams
		entityId : Engine.Entity
		addIcon : boolean
	end

	VehicleCondition : Recipe<VehicleConditionParams>

	record MaintenanceStationPoolProgressBarParams
		entityId : Engine.Entity
	end

	record SubconstructionBalanceParams
		entityId : Engine.Entity
		stepTimer : boolean
		maintenanceType : JournalEntry.Maintenance
	end

	record SendCommandButtonParams
		iconPath : string
		tooltip : string | function() : string
		makeCommand : function() : Command<ICommandData>
		isActive : function() : boolean
		isPrimary : boolean
		tag : string
	end

	record RecipeAndParamErased
		recipe : Recipe<any>
		param : any
	end

	record EntityLog
		record Entry
			durationSeconds : integer
			change : integer
			logName : string
			place : Engine.Entity
		end
		record LoggedState
			time : integer
			place : Engine.Entity
			logName : string
			state : integer -- 10x percent
		end
		entries : {Entry}
	end

	record MaintenanceBarParam
		--maintenance : integer
		entity : Engine.Entity
		maintenancePeriodText : string
		initialCalloutText : string
		gameCtx : GameContext
		showOnRightSide : boolean
		nextUpFocusRef : ReactRefWrap
	end

	record CombinedStockGroupedCountsParam
		initialCalloutTextInputPermanent : string
		initialCalloutTextInputCollapsible : string
		recipeAndParamInputCollapsible : RecipeAndParamErased

		initialCalloutTextOutputPermanent : string
		initialCalloutTextOutputCollapsible : string
		recipeAndParamOutputCollapsible : RecipeAndParamErased

		cardKey : string
		setCollapsibleExpanded : function(string, boolean)
		getCollapsibleExpanded : function(string)

		gameCtx : GameContext
		showOnRightSide : boolean
		showSimplifiedOnly : boolean
		entityId : Engine.Entity
	end

	enum IconQualityType
		"Happy"
		"Aloof"
		"Sad"
		"Positive"
		"Negative"
	end
	record RatingBarParam
		icon : TreeNodeId
		iconPath : string
		tooltip : string
		ratingText : string
		getRatingLabel : function(RatingLevel) : string
		barTooltip : string
		value : number
		valueChange : number
		numFractions : integer
		snapValueToFractions : boolean
		onClick : function()
		hideText : boolean
		showIcon : boolean
	end

	record NoiseAndPollutionParams
		noise : integer
		pollution : integer
	end

	record ProgressDisplayParam
		path : string
		text : string -- optional
		tooltip : string
		value : number
		extraValue : number --optional
		trend : number --optional
		extraChild : TreeNodeId --optional
	end

	record NotificationWidgetParams
		entity : Engine.Entity
		persistingEntity2NotificationRef : ReactRefT<{Engine.Entity : {integer}}>
	end

	MaintenanceBar : Recipe<MaintenanceBarParam>
	MaintenanceStationPoolProgressBar : Recipe<MaintenanceStationPoolProgressBarParams>
	EntityStockCountsWidget : Recipe<StockCountsWidgetParams>
	CombinedStockGroupedCounts : Recipe<CombinedStockGroupedCountsParam>
	EntityDiagramWidget : Recipe<DiagramParams>
	EntityWindowButton : Recipe<EntityWindowButtonParams>
	ActionButtonBar : Recipe<ActionButtonBarParams>
	PersonCapacityWidget : Recipe<WorkplacesProgressBarWidgetParams>
	GetDestinationIcon : function(DestinationIconParams) : TreeNodeId
	SimPersonDestinationButton :  Recipe<SimPersonDestinationButtonParams>
	GetMoveModeIcon : function(MoveMode) : TreeNodeId
	GetInhabitantsTitle : function(entityId : Engine.Entity, landmark? : boolean) : string
	InhabitantsTable : Recipe<InhabitantsTableParam>
	WorkersTable : Recipe<WorkersTableParam>
	EnterCockpitButton : Recipe2<GameContext, Engine.Entity>
	WorkplacesProgressBarWidget : Recipe<WorkplacesProgressBarWidgetParams>
	PassengersWidget : Recipe<PassengerWidgetParams>
	RatingBar : Recipe<RatingBarParam>
	SubconstructionBalance : Recipe<SubconstructionBalanceParams>
	SpeedIndicator : Recipe<Engine.Entity>
	SendCommandButton : Recipe<SendCommandButtonParams>
	NoiseAndPollution : Recipe<NoiseAndPollutionParams>
	ProgressDisplay : Recipe<ProgressDisplayParam>

	makeConfigureOnClickFunction : function(constructionEntity : Engine.Entity) : function()
	makeRecipeAndParam: function<T>(recipe : Recipe<T>, param : T) : RecipeAndParamErased
	makeStockState : function(entity : Engine.Entity) : {CargoUtil.StockConfig}
	createStockIcon : function(stockConfigs : {CargoUtil.StockConfig}, entity : Engine.Entity) : TreeNodeId
	getVehicleName : function(vehicleEntity : Engine.Entity) : string
	getEntityLog : function(entity : Engine.Entity, logNames : {string}, refLogNames : {string}, keepEntries : integer, hideLogsNoChange : {string},
		currentState? : EntityWindowUtil.EntityLog.LoggedState) : EntityWindowUtil.EntityLog
	isConstructionModifiableEngine : function(entity : Engine.Entity) : boolean

	NotificationWidget : Recipe<NotificationWidgetParams>

	ContentWidgetScrollContainer : Recipe2<{TreeNodeId}, boolean>
end

recordDef = false
