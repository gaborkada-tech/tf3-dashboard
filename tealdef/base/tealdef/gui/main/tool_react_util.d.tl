recordDef = true

global record ToolReactUtil

	-- input parameters required for most tools
	interface IToolParam
		gameCtx : GameContext
	end

	-- 'output' that can be passed from the windowWrapper recipe to the windowContent recipe
	interface ToolWindowParamPayload<TP is IToolParam>
		toolParam : TP
		setActionFn : function(actionFn : (function() : TreeNodeId), key2? : string)

		setVariantOverride : function(variant : string)
	end

	-- parameters requires to be passed into the window
	interface IToolWindowParam<TP>
		onClose : function()
		payload : ToolWindowParamPayload<TP>
	end

	registerToolWithWindow : function<TP is IToolParam, WP is IToolWindowParam<TP>>(toolName : string, windowId : string, windowRecipe : Recipe<WP>, getDebugString? : (function(toolParam : TP) : string)) : ReactToolDefinition<TP>
	registerVariantToolWithWindow : function<TP is IToolParam, WP is IToolWindowParam<TP>>(toolName : string, windowId : string, windowRecipe : Recipe<WP>, getActiveVariant : (function(toolParam : TP) : string), getDebugString? : (function(toolParam : TP) : string)) : ReactToolDefinition<TP>
	registerVariantToolWithPersistentWindows : function<TP is IToolParam, WP is IToolWindowParam<TP>>(toolName : string, getWindowId : (function(TP) : string), windowRecipe : Recipe<WP>, getActiveVariant : (function(toolParam : TP) : string), getDebugString? : (function(toolParam : TP) : string)) : ReactToolDefinition<TP>
	
	-- same as registerToolWithWindow, but without the call to react.RegisterTool()
	prepareDefaultToolWithWindowDefinition : function<TP is ToolReactUtil.IToolParam, WP is ToolReactUtil.IToolWindowParam<TP>>(toolName : string, windowId : string, windowRecipe : Recipe<WP>, getActiveVariant? : (function(toolParam : TP) : string), getDebugString? : (function(toolParam : TP) : string), getWindowIdIfPersistent? : (function(TP) : string)) : ReactToolDefinition<TP>


	interface DelegatingToolDefinition<PublicParam, InternalParam>
		delegate : ReactToolDefinition<InternalParam>
	end

	record PushToolEventParam<TP, DP>
		tool : DelegatingToolDefinition<TP, DP>
		key : string
		param : TP
		allowStacking : boolean
	end
	record PopToolEventParam<TP, DP>
		tool : DelegatingToolDefinition<TP, DP>
		key : string
	end


	registerDelegatingTool : function<PublicParam, InternalParam>(def : ReactToolDefinition<InternalParam>) : DelegatingToolDefinition<PublicParam, InternalParam>

	firePushToolEvent : function<TP, DP>(evtParam : PushToolEventParam<TP, DP>)
	firePopToolEvent : function<TP, DP>(evtParam : PopToolEventParam<TP, DP>)
	onPushToolEvent : function<TP, DP>(tool : DelegatingToolDefinition<TP, DP>, onPush : function(evtParam : ToolReactUtil.PushToolEventParam<TP, DP>))
	onPopToolEvent : function<TP, DP>(tool : DelegatingToolDefinition<TP, DP>, onPop : function(evtParam : ToolReactUtil.PopToolEventParam<TP, DP>))
end

recordDef = false
