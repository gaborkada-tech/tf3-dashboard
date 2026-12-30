recordDef = true

global record GuiReactUtil
	enum LabelFontColor
		-- simple
		"Default"
		"Warning"
		"Error"
	
		-- money
		"Positive"
		"Negative"

		-- happiness/quality
		"Normal"
		"Inferior"
		"Poor"
	end

	enum LabelMode
		"Default"
		"EntityWindow"
		"EntityWindowPostfix"
		"HudIconMain"
		"HudIconLayer"
	end

	enum MouseCursor
		"Default"
		"Text"
		"Link"
		"Wait"
		"Resize"
		-- User
		"Invalid"
		"AddStopValid"
		"AddStopInvalid"
		"Camera"
		"Turn"
		"Raise"
		"TurnRaise"
		"Bulldoze"
		"None"
		"Grab"
		"Lock"
		"Unlock"
		"Config"
		"Cut"
		"Snap"
		"NoSnap"
		"Tangent"
		"Construction"
		"ConstructionTool"
		"Upgrade"
		"TerrainModify"
		"TerrainPaint"
		"PlaceAsset"
		"Rail"
		"StreetStraight"
		"Prospection"
		"CompanyMechanics"
	end

	getMouseCursorInteger : function(mouseCursor : GuiReactUtil.MouseCursor) : integer

	enum ForegroundContrast
		"Light"
		"Dark"
	end

	enum ShippingState
		"Warehouse"
		"WaitingPassenger"
		"Vehicle"
		"IndustryInput"
		"IndustryOutput"
	end

	record RichLabel
		text : string
		iconPath : string
		useEmoteWithSatisfaction : EmoteIconParam.Satisfaction
		textAfterIcon : string
	end

	record IconLabelIndicatorParams
		iconPath: string | {string}
		useEmoteWithSatisfaction : EmoteIconParam.Satisfaction
		label: string
		richLabel : RichLabel
		labelFontColor : LabelFontColor
		labelMode : LabelMode
		indicatorIconPath: string
		tooltip: string
		iconTooltip : string | {string}
		overlay : TreeNodeId
		indicator : TreeNodeId
		shippingState : ShippingState
	end
	
	record ContentLabelIndicatorParams
		content: TreeNodeId
		label: string
		richLabel : RichLabel
		labelFontColor : LabelFontColor
		labelMode : LabelMode
		labelExtraContent : TreeNodeId
		indicatorIconPath: string
		tooltip: string
		overlay : TreeNodeId
		indicator : TreeNodeId
		shippingState : ShippingState
	end

	isHudLabelMode : function(labelMode : LabelMode) : boolean

	IconLabelIndicator : Recipe<IconLabelIndicatorParams>
	
	makeContentLabelIndictator : function(params : IconLabelIndicatorParams) : TreeNodeId

	integer2TextLayout : function(value : integer, tag? : string) : TreeNodeId

	record FocusInputFieldParam<T>
		value : T
		onValueChange : function(value : T)
		onCancel : function()
		class : string
		maxLength : integer
	end
	FocusNumberInputField : Recipe<FocusInputFieldParam<number>> -- deprecated, use DoubleSpinBox instead
	FocusTextInputField : Recipe<FocusInputFieldParam<string>> -- deprecated, use TextInputField with "displayOnly" instead

	group : function(TreeNodeId) : TreeNodeId
	textColorForColor : function(color : Vec4f) : Vec4f
	foregroundColorClassForColor : function(color : Vec4f) : GuiReactUtil.ForegroundContrast
	stylingHoverClassForColor : function(color : Vec4f) : GuiReactUtil.ForegroundContrast
	makeHorizontalSpacer : function() : TreeNodeId
	makeVerticalSpacer : function() : TreeNodeId
	makeHorizontalBox : function({TreeNodeId}) : TreeNodeId
	makeVerticalBox : function({TreeNodeId}) : TreeNodeId

	--- shortcut to state:transform() with an equals call for early-out
	--- @param state The react state
	--- @param newValue The desired value
	--- @param equals Optional comparison function (defaults to table_util.deepEquals
	transformSetUnlessEqual : function<T>(state : ReactStateT<T>, newValue : T, equals? : (function(T, T) : boolean))

	record FocusTraversalScopeParam
		horizontal : boolean
		vertical : boolean
		allowBubbleUp : boolean -- if focus can't be moved further, allow the input action to be handled by ancestors (default: false)

		layout : TreeNodeId
	end
	FocusTraversalScope : Recipe<FocusTraversalScopeParam>

	record InputActionComponentParam
		iaOrder : {string}
		iaForwards : {string : React.IaForward}
		iaHandlers : {string : React.IaHandler}

		layout : TreeNodeId
	end
	InputActionComponent : Recipe<InputActionComponentParam>

	record EmoteIconParam
		enum Satisfaction
			"Happy"
			"Aloof"
			"Sad"
		end
		satisfaction : Satisfaction
		tooltip : string
		forceFocusable : boolean
	end

	EmoteIcon : Recipe<EmoteIconParam>

	record ClipperParam
		layout : TreeNodeId
	end
	Clipper : Recipe<ClipperParam>

	--- Parameter collection for usePlugins()
	record PluginScopeConfig
		--- if present, filled with a nodeRef to the first (top) plugin
		firstRef : ReactRefWrap

		--- if present, filled with a nodeRef to the last (bottom) plugin
		lastRef : ReactRefWrap

		--- insert subtrees that are not plugins ( {order : {tree}} )
		insertHardcoded : {integer : {TreeNodeId}}
	end

	usePlugins : function<ParamType>(ExtensionPoint<ParamType>, detail? : PluginScopeConfig, recipeParam : ParamType) : { TreeNodeId }
	usePlugins : function<WrappedRecipe, ParamType>(WrapperExtensionPoint<WrappedRecipe, ParamType>, detail? : PluginScopeConfig, recipeParam : ParamType) : { TreeNodeId }
	usePlugins : function(ExtensionPoint0, detail? : PluginScopeConfig) : { TreeNodeId }
	usePlugins : function<WrappedRecipe>(WrapperExtensionPoint0<WrappedRecipe>, detail? : PluginScopeConfig) : { TreeNodeId }
end

recordDef = false
