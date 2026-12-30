recordDef = true

global record LinePick 
	line : Engine.Entity
	stop : integer
	waypoint : integer
end

global record StationPick 
	stationGroupEntity : Engine.Entity
	stationEntity : Engine.Entity
	terminalNumber : integer
	stationTerminal : Type.StationTerminal
end

global record SignalPick 
	signalEntity : Engine.Entity
	signalIndex : integer
end

global record SelectorPick
	line : LinePick
	station : StationPick
	signal : SignalPick
	transportVehicle : Engine.Entity
	vehicleDepotEntity : Engine.Entity
end

global record SelectorTooltipConfig
	actionTooltipFn : Recipe<any>
	actionTooltipParam : any
end

global record LineStationVehicleSelectorParams
	parent : ReactNodeRef
	onBack : function()
	onSelectNothing : function() : boolean
	onSelect : function(SelectorPick) : boolean -- return true to reset hover state
	onSelectSecondary : function(SelectorPick) : boolean -- return true to reset hover state
	processMouseEvent : function(Gui.Mouse.Event)
	onHover : function(SelectorPick)
	filter : function(entity : Engine.Entity) : boolean
	terminalFilter : function(stationGroupOrSignal : Engine.Entity, stationTerminal : StationTerminal, flatTerminalIndex : integer)
	lineViewerVisible : boolean
	lineViewerSupport : boolean
	showTerminals : boolean
	lineDataLayer : boolean
	lineSelectable : boolean
	mouseCursor : integer
	carriers : {Carrier}
	highlightedEntities : {Engine.Entity}
	highlightedTerminal : StationTerminal
	highlightedTerminalNodes : {{Engine.Entity, StationTerminal}}
	wholeLinePick : boolean
	fallbackHover : SelectorPick
	tooltipStateHolder : ReactRefT<ReactStateT<SelectorTooltipConfig>>
	hudIconManagerConfig : Builtin.HudIconManagerConfigParam
end

recordDef = false
