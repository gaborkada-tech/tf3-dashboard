recordDef = true

global type LVMMode -- defined in line_util.d.tl

global record LVMFilterConfig
	categories : { StatisticsRecipeParams.Category }
	onlyVisible : StatisticsRecipeParams.OnlyVisible
end

global record VehicleStoreOpenInfo
	depot : Engine.Entity
	line : Engine.Entity
	vehicleStoreMode : VehicleStore.VehicleStoreMode
end

global record LineAndDepotListParams
	filterState : ReactStateT<StatisticsReactUtil.FilterState>
	filterConfigState : ReactStateT<LVMFilterConfig>

	lineManagerActionButtonsRef : ReactRefWrap
	preferredInitialSelectionRowKey : ReactStateT<Engine.Entity>
	scrollToNewLineRef : ReactRefT<Engine.Entity>

	commonParams : CommonActionParams
end

global record LineAndDepotListApi
	scrollToRow : function(entity : Engine.Entity, forceTopAlign : boolean)
	isLineSelected : function(lineEntity : Engine.Entity) : boolean
	isDepotSelected : function(depotEntity : Engine.Entity) : boolean
	selectLine : function(lineEntity : Engine.Entity, selectEntity : boolean, selectSegment : integer) 
	selectDepot : function(depotEntity : Engine.Entity, selectEntity : boolean)
	deselectAllLinesAndDepots : function()
	removeLineFromList : function(lineEntity : Engine.Entity, deleteLine : boolean)
end

global record VehicleManagerParams
	gameCtx : GameContext

	vehicleManagerActionButtonsRef : ReactRefWrap
	vehicleListRef : ReactRefWrap
	firstStopToSendSchemesRef : ReactRefT<{FirstStopToSend.Scheme}>
	firstStopToSendSchemeMapRef : ReactRefT<{Carrier : FirstStopToSend.Schemes}>

	afterSendingToLineFixup : function(sentEntities : {Engine.Entity})
	scrollToRow : function(row : Engine.Entity, forceTopAlign : boolean)

	sendToLineDisabledState : ReactStateT<boolean>
	vehicleStoreEventParamState : ReactStateT<VehicleStoreWindow.VehicleStoreEventParam>

	commonParams : CommonActionParams
end

global record VehicleManagerApi
	addVehiclesToVehicleListAndSelect : function(vehicleEntities : {Engine.Entity})
	removeVehiclesFromVehicleList : function(vehicleEntities : {Engine.Entity})
	isVehicleInVehicleList : function(vehicleEntity : Engine.Entity) : boolean
	areAnyVehiclesInVehicleList : function() : boolean
	selectVehicles : function(vehicleEntities : {Engine.Entity}, selectEntities : boolean)
	isVehicleSelected : function(vehicleEntity : Engine.Entity) : boolean
	numberSelectedVehicles : function() : integer
	sendVehiclesToLine : function(
		selection : {Engine.Entity},
		lineEntity : Engine.Entity,
		sendScheme : FirstStopToSend.Scheme,
		callback : function(sentEntities : {Engine.Entity})
	)
	sendVehiclesToDepot : function(selection : {Engine.Entity}, depotEntity : Engine.Entity)
	clearVehicleList : function()
	closeVehicleStore : function()
end

global record VehicleManagerState
	vehicleListEntitiesSelected : {EntityUtil.EntityAndRevision}
	vehicleListEntitiesUnselected : {EntityUtil.EntityAndRevision}
	carriers : {Carrier}
end

global record LineManagerState
	lineListEntitiesSelected : {EntityUtil.EntityAndRevision}
	lineListEntitiesUnselected : {EntityUtil.EntityAndRevision}
	depotListEntitiesSelected : {EntityUtil.EntityAndRevision}
	depotListEntitiesUnselected : {EntityUtil.EntityAndRevision}
end

global record AutoRename
	record RenameParams
		lineEntity : Engine.Entity
		reactLine : Line.ReactLine
	end

	record SchemeComponent
		schemeComponentNameRaw : string
		schemeComponentNameTranslated : string
		renameFnDefinition : ScriptRef
	end

	record Scheme
		schemeNameRaw : string
		schemeNameTranslated : string
		sortKey : integer
		formatString : string
		formatParams : {string : string} -- key : schemeComponentNameRaw
	end
end

global record FirstStopToSend
	record SendParams
		vehicleEntities : {Engine.Entity}
		lineEntity : Engine.Entity
	end

	record Scheme
		schemeNameRaw : string
		schemeNameTranslated : string
		sortKey : integer
		firstStopToSendFnDefinition : ScriptRef
	end

	record Schemes -- schemeNameRaw
		supportsPassengers : string
		cargoOnly : string
	end

	record VehicleData
		carrier : Carrier
		supportsPassengers : boolean
	end
end

global record DuplicateVehiclesParam
	vehicleEntities : {Engine.Entity}
	addFeedback : function(
		message : string,
		mode : string,
		dialogData : FeedbackListUtil.FeedbackDialogParam,
		id : number
	)
	onBuy : function(resultEntities : {{Engine.Entity, Engine.Revision}})
end

global record ManagerWindow
	record ManagerWindowEventParam
		openWithLineEntity : Engine.Entity
		openWithDepotEntity : Engine.Entity
		openWithVehicleEntities : {Engine.Entity}
		sendToLineMode : boolean
	end

	record ManagerToolParam is ToolReactUtil.IToolParam
		openWithLineEntity : Engine.Entity
		openWithVehicleEntities : {Engine.Entity}
		openWithDepotEntity : Engine.Entity
		sendToLineMode : boolean
		vehicleManagerStateRef : ReactRefT<VehicleManagerState>
		lineManagerStateRef : ReactRefT<LineManagerState>
		lvmFilterStateRef : ReactRefT<StatisticsReactUtil.FilterState>
		storedLVMModeRef : ReactRefT<{LVMMode, any}>
		autoRenameSchemeComponentsMapRef : ReactRefT<{string : AutoRename.SchemeComponent}>
		autoRenameSchemesRef : ReactRefT<{AutoRename.Scheme}>
		autoRenameSchemeRef : ReactRefT<AutoRename.Scheme>
		firstStopToSendSchemesRef : ReactRefT<{FirstStopToSend.Scheme}>
		firstStopToSendSchemeMapRef : ReactRefT<{Carrier : FirstStopToSend.Schemes}>
		needsToUpdateThenConsumeUpdate : function() : boolean
		onBack : function()
	end

	record ManagerEntryPointParam
		gameCtx : GameContext
	end

	ManagerEntryPoint : Recipe<ManagerEntryPointParam>
	ManagerTool : ReactToolDefinition<ManagerToolParam>
	ManagerToolWindow : Recipe<ToolReactUtil.IToolWindowParam<ManagerToolParam>>
	ManagerWindowContent : Recipe<ToolReactUtil.ToolWindowParamPayload<ManagerToolParam>>
end

recordDef = false
