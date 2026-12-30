recordDef = true

global record ScriptParamUtil
	record ParamForUi
		enum IconStyle
			"Default"
			"Colored"
		end
		uiType : ScriptParamType
		iconStyle : IconStyle
		name : string
		values : {string}
		numbers : {number}
		tooltips : {string}
		defaultIndex : integer
		hideLabel : boolean

		-- allows to delay onValueChange (e.g. when dragging a slider, it will delay onValueChange to mouse release)
		allowCoalesce : boolean

		makeCompactButtonFn : function(value : number) : TreeNodeId
		formatValueFn : function (value : number) : string
		stepValueFn : function(value : number, direction : integer, precise : boolean) : number
	end
	
	record CompSimpleParam is IRecipeParamWithMeta
		scriptParam : ParamForUi
		currentValue : number
		onValueChange : function(number)
		toggleButtonsFlowLayout : boolean
		vertical : boolean
		compact : boolean
		addSpacer : boolean
		disableGamepadNavigation : boolean
		onHover : function(boolean)
		gameCtx : GameContext
		updateCurrentValue : boolean
	end

	buildScriptParamCompSimple : function(param : CompSimpleParam) : TreeNodeId

	-- filteredIndices are expected to be unique and sorted ascending --> these indices get filtered AWAY!
	buildScriptParamComp : function(scriptParam : ScriptParam,
									initialIndex : integer,
									onValueChange : function(integer),
									addSpacer? : boolean,
									toggleButtonsFlowLayout? : boolean,
									onHover? : function(boolean),
									allowCoalesce? : boolean) : TreeNodeId

	-- filteredIndices are expected to be unique and sorted ascending --> these indices get filtered AWAY!
	searchAndBuildScriptParamComp : function(
		key : string,
		getModParam : function(field : string) : number,
		setModParamField : function(field : string, value : number),
		addSpacer? : boolean,
		onHover? : function(isSelected : boolean),
		filterTags? : {string},
		allowCoalesce? : boolean
	) : MenuIconReactUtil.HintWidgetParam.Data, TreeNodeId

	wrap : function(
		text : string,
		vertical : boolean,
		node : TreeNodeId,
		addSpacer? : boolean,
		onHover? : function(boolean),
		extraClass? : string
	) : TreeNodeId

	getScriptParam : function(key : string, filterTags? : {string}) : ScriptParam
	clampScriptParamToDiscreteValue : function(value : number, scriptParam : ScriptParam) : number
	clampScriptParamValueIndex : function(value : number, scriptParam : ScriptParam) : integer

	getScriptParamDefaultValue : function(numbers: {number}, defaultIndex : integer) : number
	getScriptParamDefaultValueIndex : function(numbers: {number}, defaultIndex : integer) : integer
	getScriptParamLabel : function(key : string, value : number, filterTags? : {string}) : string

	-- get first match of the value (among all filterTags), or nil of no exact match
	getScriptParamLabelUnfiltered : function(key : string, value : number) : string
end

recordDef = false
