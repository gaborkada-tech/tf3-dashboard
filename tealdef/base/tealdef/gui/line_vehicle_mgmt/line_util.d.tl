recordDef = true

global type VehicleStoreOpenInfo -- defined in manager_window.d.tl

global record LineUtil
	record LineSelectionDetails
		entity : Engine.Entity
		stopNumber : integer -- 1-based index of the Via
	
		apiStopIndex0 : integer
		apiWaypointIndex : integer
	end
	
	record StationSelectionDetails
		stationGroup : Engine.Entity
	
		-- the following are all nil if no specific station/terminal is selected
	
		stationIndex1 : integer -- 1-based index in stationGroup
		station : Engine.Entity
		terminalIndex1 : integer -- 1-based index in station
		flatStationTerminalIndex1 : integer -- 1-based index in all station/terminal pairs of the station group.
	end
	
	record SignalSelectionDetails
		signal : Engine.Entity
		signalIndex1 : integer -- 1-based index in signalList
	end

	record StopSelectionDetails
		station : StationSelectionDetails

		line : Engine.Entity
		stopNumber : integer -- 1-based index of the Via

		apiStopIndex0 : integer
	end

	record WaypointSelectionDetails
		line : Engine.Entity
		stopNumber : integer -- 1-based index of the Via

		apiStopIndex0 : integer
		tag : integer
	end

	record TransportNetworkEdgeSelectionDetails
		snap : EdgePos
	end

	record VehicleDepotDetails
		entity : Engine.Entity
		removeFromList : boolean
	end

	record SelectionDetails
		entity : Engine.Entity -- use if it is only an entity, without additional detail infos
		line : LineSelectionDetails
		station : StationSelectionDetails
		signal : SignalSelectionDetails
		stop : StopSelectionDetails
		waypoint : WaypointSelectionDetails
		transportNetworkEdge : TransportNetworkEdgeSelectionDetails
		world : Gui.SelectionDetails.World
		vehicleDepot : VehicleDepotDetails
		townData : Gui.SelectionDetails.Town
	end

	record TerminalAlternative
		alternativePossible : boolean
		alternativeSelected : boolean
		color : Vec4f
	end

	record LineHasVehicles
		hasNoVehicles : boolean

		hasRoadVehicles : boolean
		hasRailVehicles : boolean
		hasTramVehicles : boolean
		hasAirVehicles : boolean
		hasWaterVehicles : boolean

		hasPlanes : boolean
		hasSmallPlanes : boolean
		hasHelicopters : boolean
		hasShips : boolean
		hasSmallShips : boolean

		hasLightrailRail : boolean
		hasLightrailTram : boolean
	end

	record RecipeAndParamErased
		recipe : Recipe<any>
		param : any
	end

	record GuiContextState
		-- the set of input actions depend on the internal state (e.g. on what entity is hovered)
		-- IAs are always a bit delayed, as they might go to the element hovered in the previous frame, while mouse clicks don't need the extra roundtrip to update hover	
		inputActions : {string}
		iaForwards : {string : React.IaForward}
		iaHandlers : {string : {React.IaHandler, any, any}}
	
		-- there is no IA for mouse clicks yet, so call this handler instead
		handleClick : function()
	
		tooltip : RecipeAndParamErased

		mouseCursor : integer
		terrainCirclePolicy : Builtin.TerrainCirclePolicy
		highlightLine : LineUtil.LineSelectionDetails
		highlightStop : Gui.SelectionDetails.Stop
		highlightTerminal : {Engine.Entity, StationTerminal}
		highlightWaypoint : {Engine.Entity, integer, integer}
		snapPreview : Gui.SelectionDetails.TransportNetworkEdge
		player : boolean
		disableCreateNewLine : boolean

		showNavigableLayer : boolean

		showTerminalsForLine : Engine.Entity
		
		componentsFilter : {Engine.ComponentType}
		unselectableComponents : {Engine.ComponentType}

		hudMaster : Recipe2<Builtin.HudIconParam, CommonActionParams>

		carriers : {Carrier}
	end
		
	record ContextBuilder
		iaHandler : function(
			iaKey : string,
			handler : function(),
			handler_compareProxy : any,
			isEnabled : (function() : boolean),
			isEnabled_compareProxy : any,
			promptTextOverride? : string
		)
		iaHandlerExtended : function(
			iaKey : string,
			handler : function(Gui.InputAction.InvokeData),
			handler_compareProxy : any,
			isEnabled : (function() : boolean),
			isEnabled_compareProxy : any,
			promptTextOverride? : string
		)
		iaForward : function(iaKey : string, target : ReactRefWrap, asIaKey : string)
		iaClick : function(handleClick : function()) -- note: currently, this is also triggered with IA_SELECT
		iaClickOrSelect : function(
			handleClickOrSelect : function(),
			handleClickOrSelect_compareProxy : any,
			isEnabled : (function() : boolean),
			isEnabled_compareProxy : any
		)
		tooltip : function<T>(recipe : Recipe<T>, param : T)
		setShowNavigableLayer : function(showNavigableLayer : boolean)
		highlightLine : function(lineEntity : Engine.Entity, stopNumber : integer)
		highlightTerminal : function(station : LineUtil.StationSelectionDetails)
		highlightStop : function(stop : LineUtil.StopSelectionDetails)
		highlightSignal : function(signal : LineUtil.SignalSelectionDetails)
		highlightWaypoint : function(waypoint : LineUtil.WaypointSelectionDetails)
		showSnapPreview : function(snap : LineUtil.TransportNetworkEdgeSelectionDetails)
		setPlayer : function(player : boolean)
		showTerminalsForLine : function(lineEntity : Engine.Entity)
		setComponentsFilter : function(passComponents : {Engine.ComponentType})
		setUnselectableComponents : function(failComponents : {Engine.ComponentType})
		setHudMaster : function<T is CommonActionParams>(masterRecipe : Recipe2<Builtin.HudIconParam, T>)
		setMouseCursor : function(mouseCursor : integer)
		setTerrainCirclePolicy : function(terrainCirclePolicy : Builtin.TerrainCirclePolicy)

		result : GuiContextState
	end

	autoAssignTerminals : function(entity : Engine.Entity, path : {Line.ReactVia}) : {Engine.Component.Line.Stop}
	makeLineColor : function(Engine.Entity) : Vec3f
	makeLineName : function(Engine.Entity) : string
	getReactLineFromGameState : function(Engine.Entity) : Line.ReactLine
	computeStopAndWaypointIndex0 : function(line : Engine.Entity, stopNumber : integer) : {integer, integer}
	computeWaypointIndex0FromTag : function(line : Engine.Entity, stopIndex0 : integer, waypointTag : integer) : integer
	computeStopNumber : function(line : Engine.Entity, stopIndex0 : integer, apiWaypointIndex : integer) : integer
	convertDetails : function(entity : Engine.Entity, apiDetails : Gui.SelectionDetails) : SelectionDetails
	makeNewStop : function(details : StationSelectionDetails) : Line.ReactVia
	applyInputActionConfig : function(guiCtx : GuiContextState)
	guiContextEquals : function(old : GuiContextState, newContext : GuiContextState) : boolean
	useContextState : function(
		prepareContextBuilder? : (function() : LineUtil.ContextBuilder), 
		updateIA? : function(ctx : LineUtil.GuiContextState)) : (LineUtil.GuiContextState, function(ctx : LineUtil.GuiContextState))
	MakeContextBuilder : function() : ContextBuilder
	makeLineActionDescriptor : function<CommonParams, Mode>(
		commonParams : CommonActionParams,
		gameCtx : GameContext,
		parent : ReactNodeRef,
		switchMode : function(newMode : {Mode, any | LineUtil.StopSelectionDetails | nil}),
		lineVisualizations : {Builtin.Type.LineVisualization},
		continuousRenderLine : Engine.Entity,
		highlightedEntities : {Engine.Entity},
		oldContext : GuiContextState,
		pickedEntity : function(details : LineUtil.SelectionDetails) : LineUtil.GuiContextState,
		processMosueEvent : function(evt : Gui.Mouse.Event) : boolean,
		lineSelectable : boolean,
		showTownDistrictColors : boolean,
		pushTownIconsToBack : boolean,
		isGamepadInputMode : boolean,
		lvm2D3DMode : LVM2D3DMode,
		horizontalPromptList : boolean,
		preferLineOverTNEdge : boolean
	) : TreeNodeId
	getStationHudPath : function(carrier : Carrier, depot : boolean, cargo : boolean) : string
	getLineCarriers : function(line : Line.ReactLine) : {Carrier : boolean}
	isWaypointTooClose : function(line : Line.ReactLine, position : Vec3f, ignoreStopNumber : integer) : boolean
	calculateFrequencySeconds : function(entityId : Engine.Entity) : integer
	getVehicleInstructionName : function(vehicleEntity : Engine.Entity) : string
	autoLoadConfig : function(line : Line.ReactLine)

	isTerminalCargoTypeAllowed : function(stop : Line.ReactTerminal, cargoTypeId : CargoTypeId) : boolean
	getTerminalAlternative : function(details : LineUtil.StationSelectionDetails, lineState : Line.ReactLine, stopNumber : integer) : LineUtil.TerminalAlternative
	isLineCompatibleWithTransportMode : function(lineEntity : Engine.Entity, tm : TransportMode) : boolean
	getLineHasVehicles : function(lineEntity : Engine.Entity) : LineUtil.LineHasVehicles
	getLineAndVehicleCompatibleTransportModesAndCarrier : function(
		vehicleEntities : {Engine.Entity}
	) : VehicleStoreUtil.TransportModesAndCarrier
	isStopProtected : function(
		lineEntity : Engine.Entity,
		stationGroupEntity : Engine.Entity,
		protectedEntities : {Engine.Entity : GameContext.Filters.ProtectionConfig|boolean}
	) : boolean

	getBestDepotForLine : function(lineEntity : Engine.Entity) : Engine.Entity

	getTerminal : function(stop : Line.ReactTerminal) : Terminal
	getTerminalLength : function(stationEntity : Engine.Entity, terminalIndex1 : integer) : number

	record DepotAndLineParams
		depot : Engine.Entity
		line : Engine.Entity
	end

	enum RelaxationType
		"Catenary"
		"Road"
		"Train"
		"TramLanes"
		"TramTrack"
	end
	getRelaxationType : function(okModes : {TransportMode : boolean}, relaxedModes : {TransportMode : boolean}, allowedModes : {TransportMode : boolean}) : LineUtil.RelaxationType
	getRelaxationText : function(relaxationType : RelaxationType) : string

	-- __DEPRECATED__ use api.engine.util.line.filterLineCarriers
	-- filterLine : function(allowedCarriers : {Carrier}, lineEntity : Engine.Entity) : boolean
end

global enum LVMMode
	"MAIN" -- no line selected, not sending to line; the default state
	"SEND_TO_LINE" -- selected vehicles to send to line or depot
	"SEGMENT" -- segment selected (can add stops here)
	"MOVE_STOP" -- grabbed a stop to be moved
	"MOVE_WAYPOINT" -- grabbed a waypoint to be moved
end

global enum LVM2D3DMode
	"2D"
	"3D"
end

global enum LVMSection
	"LM" -- line manager section
	"VM" -- vehicle manager section
	"LP" -- line panel section
end

global enum LVMActionButtons
	"LMAB" -- line manager action buttons
	"VMAB" -- vehicle manager action buttons
	"LPLAB" -- line panel line action buttons
	"LPDAB" -- line panel depot action buttons
	"LPPAB" -- line panel placeholder action buttons
	"NONE" -- focus not in any action buttons
end

global type VehicleManagerParams -- defined in manager_window.d.tl
global type VehicleManagerApi -- defined in manager_window.d.tl
global type VehicleManagerState -- defined in manager_window.d.tl
global type LineManagerState -- defined in manager_window.d.tl
global type LineAndDepotListParams -- define in manager_window.d.tl
global type LineAndDepotListApi -- defined in manager_window.d.tl

global record LVMCountData
	-- considering all player lines
	countLinesWithProblems : integer
	countLinesSelected : integer
	countLinesUnselected : integer
	selectionRatioLines : number

	-- considering all player depots
	countDepotsSelected : integer
	countDepotsUnselected : integer
	selectionRatioDepots : number

	-- considering vehicles of selected lines
	countVehiclesWithProblems : integer
	countVehiclesSelected : integer
	countVehiclesUnselected : integer
	selectionRatioVehicles : number
end

global record ProblemCache
	vehiclesAndProblems : {{{Engine.Entity}, VehicleProblem}}
	vehiclesWithRoundTrips : {Engine.Entity : integer}
	line2misconfiguredLines : {Engine.Entity : {LineIssue}}
	line2detailedLineProblems : {Engine.Entity : {{UtilLine.StopState}}}
	line2problem : {Engine.Entity : boolean}
	vehicle2problem : {Engine.Entity : boolean}
	line2vehicleProblemCount : {Engine.Entity : integer}
end

global record LVMDisplayData
	notificationProblemColor : Vec4f
	contrastColor : Vec4f
	textColor : Vec4f
	waypointColor : Vec4f
	selectedLineColor : Vec4f
end

global record VehicleProblems
	vehicles2problem : {Engine.Entity : boolean}
	problemCount : integer
end

global record LVMButtonIAs
	btn2D3D_Switch : string

	btn2D_ActionButtons : string
	btn3D_Move : string -- also locate

	btn2D_MoreOptions : string
	btn3D_Configure : string

	btn2D_NextSection : string
	btn3D_Delete : string

	btn2D_MoveStopHold : string

	btnMore_SendToLine : string
	btnMore_NewLine : string
	btnMore_DeleteSell : string
	btnMore_BuyVehicle : string

	modifier3D_PreferWaypoint : string
end

global record LVMDeleteSell
	focusedLine : Engine.Entity
	focusedVehicle : Engine.Entity

	focusedStopLine : Engine.Entity
	focusedStopNumber : integer
	focusedApiStopIndex0 : integer
end

global record BufferedLVMSendData
	line : Engine.Entity
	vehicle : Engine.Entity
	stopToSend : integer
end

global record LVMDnDData
	dragStartLineEntity : Engine.Entity
	dragStartLineRevision : Engine.Revision
end

global record LVMIconPaths
	rowRename : string
	rowConfigure : string
	rowMove : string
	rowDelete : string
	rowSelectTerminals : string
	rowLocate : string
	rowRemove : string
	rowCart : string
	rowPaint : string

	problemAlert : string
	problemArrow : string

	alternativeTerminal : string

	regSelectTerminals : string
	regRename : string
	regAutoRename : string
	regFilterVisible : string
	regGradient : string
	regDragGrip : string

	abNewLine : string
	abSendToLine : string
	abBuyVehicles : string
	abFilterVisible : string
	abFilterRoad : string
	abFilterTram : string
	abFilterRail : string
	abFilterWater : string
	abFilterAir : string
	abFilterCargo : string
	abFilterPassenger : string
	abFilterProblems : string
	abReverse : string
	abStartStop : string
	abPaint : string
	abDuplicate : string
	abReplace : string
	abConfigure : string
	abSendToDepot : string
	abSell : string
	abAutoRename : string

	hudTerminal : string
	hudConfigureNone : string
	hudConfigure : string
	hudMove : string
	hudAdd : string
	hudRemove : string
end

global interface CommonActionParams
	gameCtx : GameContext
	parent : ReactNodeRef
	lvmButtonIAs : LVMButtonIAs
	iconPaths : LVMIconPaths

	lineState : ReactStateT<Line.ReactLine>
	problemCacheState : ReactStateT<ProblemCache>
	countDataState : ReactStateT<LVMCountData>
	gamepadInputModeState : ReactStateT<boolean>
	lvm2D3DModeState : ReactStateT<LVM2D3DMode>
	lvmSectionState : ReactStateT<LVMSection>
	lvmActionButtonsState : ReactStateT<LVMActionButtons>
	moreOptionsState : ReactStateT<boolean>
	sendToLineHoveredLineState : ReactStateT<Engine.Entity>
	preferLineOverTNEdgeState : ReactStateT<boolean>
	creatingNewLineState : ReactStateT<boolean>
	gamepadNo3DSelectionInfoState : ReactStateT<boolean>

	vehicleManagerStateRef : ReactRefT<VehicleManagerState>
	lineManagerStateRef : ReactRefT<LineManagerState>
	vehicleManagerRef : ReactRefWrapApiT<VehicleManagerParams, VehicleManagerApi>
	lineAndDepotListRef : ReactRefWrapApiT<LineAndDepotListParams, LineAndDepotListApi>
	vehicleStoreOpenForDepotAndLineRef : ReactRefT<VehicleStoreOpenInfo>
	deleteSellRef : ReactRefT<LVMDeleteSell>
	forceUpdateTag : ReactRefT<string>
	bufferedSendDataRef : ReactRefT<{BufferedLVMSendData}>
	prevLvmModeRef : ReactRefT<{LVMMode, any}>
	lvmDnDDataRef : ReactRefT<LVMDnDData>
	addStopHoveredStationRef : ReactRefT<LineUtil.StationSelectionDetails>

	configureLinesPopoverPosRef : ReactRefWrap
	sendToLinePopoverPosRef : ReactRefWrap
	btnBuyVehiclesRef : ReactRefWrap
	btnSendToLineRef : ReactRefWrap
	btnNewLineRef : ReactRefWrap

	switchMode : function(newMode : {LVMMode, any | LineUtil.StopSelectionDetails})
	switchToPrevMode : function()
	getModeState : function() : {LVMMode, any}
	addFeedback : function(
		message : string,
		mode : string,
		dialogData : FeedbackListUtil.FeedbackDialogParam,
		id : number
	)
	updateIA : function(newContext : LineUtil.GuiContextState)
	onProcessMouseEvent : function(evt : Gui.Mouse.Event) : boolean
	accessNotificationCacheFn : function(entity : Engine.Entity) : {Notification}
	carrierFn : function() : {Carrier}
	lineCapacityFilterFn : function(lineEntity : Engine.Entity) : boolean
	isCapacityFilterActiveFn : function() : boolean
	lineProblemFilterFn : function(lineEntity : Engine.Entity) : boolean
	isProblemFilterActiveFn : function() : boolean
	getDisableHudInteraction : function() : boolean
	resetLVMDnDData : function()

	getFirstStopToSendTo : function(
		vehicleToSendToLine : Engine.Entity,
		lineToSendTo : Engine.Entity
	) : integer

	addDepotVehiclesToDepotVehicleCompare : function(depotEntity : Engine.Entity)
	removeDepotVehiclesFromDepotVehicleCompare : function(depotEntity : Engine.Entity)
	addVehicleToDepotVehicleCompare : function(
		vehicleEntity : Engine.Entity,
		depotEntity : Engine.Entity
	)
	removeVehicleFromDepotVehicleCompare : function(vehicleEntity : Engine.Entity)
	clearDepotVehicleCompare : function()

	newLine : function(
		newLineStartingWithStation : LineUtil.StationSelectionDetails,
		vehicleEntities : {Engine.Entity}
	)
	selectLine : function(
		LineUtil.LineSelectionDetails,
		scrollToRow : boolean,
		selectSegment : integer
	)
	deleteGamepadFocusedLine : function()

	addStop : function(
		station : LineUtil.StationSelectionDetails,
		insertAtStopNumber : integer
	)
	removeStop : function(stop : LineUtil.StopSelectionDetails)
	moveStop : function(movingStop : LineUtil.StopSelectionDetails, station : LineUtil.StationSelectionDetails)
	moveVia : function(oldStopNumber : integer, newStopNumber : integer)
	addAlternativeTerminal : function(details : LineUtil.StationSelectionDetails)
	removeAlternativeTerminal : function(details : LineUtil.StationSelectionDetails)
	selectAlternativeTerminal : function(
		stopNumber : integer,
		stationIndex1 : integer,
		terminalIndex1 : integer,
		add : boolean
	)
	changeMainTerminal : function(
		stopNumber : integer,
		stationIndex1 : integer,
		terminalIndex1 : integer
	)
	addWaypoint : function(
		waypoint : Waypoint,
		insertAtStopNumber : integer
	)
	removeWaypoint : function(waypoint : LineUtil.WaypointSelectionDetails)
	moveWaypoint : function(movingWaypoint : LineUtil.WaypointSelectionDetails, apiWaypoint : Waypoint)
	setPassengerLoad : function(stopNumber : integer, enabled : boolean) -- stopNumber is the 1-based index in ReactLine.path

	addOrRemoveVehicleToVehicleList : function(
		vehicleDepotDetails : LineUtil.VehicleDepotDetails
	)
	addOrRemoveDepotVehiclesToVehicleList : function(
		vehicleDepotDetails : LineUtil.VehicleDepotDetails
	)
	addOrRemoveLineVehiclesToVehicleList : function(
		lineEntity : Engine.Entity,
		removeFromList : boolean,
		clearList : boolean
	)
	isVehicleSelected : function(vehicleEntity : Engine.Entity) : boolean
	isVehicleInVehicleList : function(vehicleEntity : Engine.Entity) : boolean
	selectOrDeselectVehicleInVehicleList : function(
		vehicleEntity : Engine.Entity,
		selectVehicle : boolean
	)
	areAllDepotVehiclesInVehicleList : function(vehicleDepotEntity : Engine.Entity) : boolean

	openVehicleDepot : function(
		depotEntity : Engine.Entity,
		lineEntity : Engine.Entity
	)
	areAnyVehiclesInDepot : function(vehicleDepotEntity : Engine.Entity) : boolean
	selectOrDeselectDepot : function(vehicleDepotDetails : LineUtil.VehicleDepotDetails)

	sendVehiclesToLine : function(
		selection : {Engine.Entity},
		lineEntity : Engine.Entity
	)
	sendVehiclesToDepot : function(
		selection : {Engine.Entity},
		depotEntity : Engine.Entity
	)

	openWarehouse : function(warehouseEntity : Engine.Entity)
	sellVehicle : function(vehicleEntity : Engine.Entity)
	openCargoFilter : function(
		where : LineUtil.StopSelectionDetails,
		pos : Vec2f, onClose? : function()
	)
	closeCargoFilter : function()

	btnNewLineEnabled : function() : boolean
	btnNewLineOnClick : function()
	btnSendToLineEnabled : function() : boolean
	btnSendToLineOnClick : function()
	btnBuyVehiclesEnabled : function() : boolean
	btnBuyVehiclesOnClick : function()
end

global record LineManagerPanelParams
	commonParams : CommonActionParams
end

recordDef = false
