recordDef = true

global record LineReactUtil
	record NameTextViewParams
		entity : Engine.Entity
		locationButton : boolean
		stackEntityOpen : boolean
		nameEntity : Engine.Entity
		onClickOverride : function(Engine.Entity)
		editMode : boolean
		tooltip : string
		styleClass : string
		maxLength : integer
	end

	record ManagerNotificationWidgetParams
		entity : Engine.Entity
		persistingEntity2NotificationRef : ReactRefT<{Engine.Entity : {integer}}>
	end

	ManagerNotificationWidget : Recipe<ManagerNotificationWidgetParams>
	VehicleInstructionsIcon : Recipe<Engine.Entity>
	VehicleInstructionsName : Recipe2<Engine.Entity, boolean>

	record LocateButtonParam
		entity : Engine.Entity
		position : Vec3f
		edgePos : EdgePos
		tooltip : string
		iconPathOverride : string
	end

	getSlimDepotIconPath : function(depotEntity : Engine.Entity) : string
	makeTooltip : function(text : string) : TreeNodeId
	makeTerminalIndicator : function(
		terminalNumber : integer,
		slim : boolean,
		labelOverride? : string
	) : TreeNodeId
	makeTerminalStopIndicator : function(
		terminalNumber : integer,
		stopName : string
	) : TreeNodeId
	LocateButton : Recipe<LocateButtonParam>
	makeEntityWindowButton : function(
		text : string,
		entity : Engine.Entity,
		tabIndex? : integer,
		content? : TreeNodeId,
		stack? : boolean,
		onClickOverride? : function(Engine.Entity),
		tooltip? : string,
		styleClass? : string
	) : TreeNodeId

	record ColorWidgetParam
		entity : Engine.Entity
		color : Vec3f
		tooltip : string
		onClick : function()
	end
	ColorWidget : Recipe<ColorWidgetParam>
	
	NameTextView : Recipe<NameTextViewParams>

	LineOrDepotButton : Recipe3<Engine.Entity, function(Engine.Entity, boolean), string>

	LineColorPicker : Recipe2<Engine.Entity, boolean>

	record LineBalanceParams
		entity : Engine.Entity
		stepTimer : boolean
	end
	LineBalance : Recipe<LineBalanceParams>

	record LineTransportedParams
		entity : Engine.Entity
		stepTimer : boolean
	end
	LineTransported : Recipe<LineTransportedParams>

	record LineCargoDisplayParams
		lineEntity : Engine.Entity
		stopIndex : integer
		neutralBackground : boolean
		stopCargoDisplay : boolean -- otherwise whole line

		configureStopButton : boolean
		onValueChange : function(val : boolean)
		toggled : boolean
		stepTimer : boolean
		passengersEnabled : boolean -- required if configureStopButton is set
		onPassengerLoadToggle : function(enabled : boolean) -- required if configureStopButton is set
	end
	LineCargoDisplay : Recipe<LineCargoDisplayParams>
end

recordDef = false
