recordDef = true

global record SelectorReactUtil
	record DefaultSelectorCompParams
		meta : Meta
		refRC : ReactRefWrapApiT<Builtin.RendererComponentParam, Builtin.RenderComponentAPI>
		inspectorMode : boolean
		gameCtx : GameContext
		invertedSelectionColors : boolean
	end

	record InspectorToolParam
		-- empty
	end
	record InspectorToolParamInternal
		activate : function(setActionFn : function((function() : TreeNodeId), ?string))
		deactivate : function()
	end
	
	defaultHudIconFilter : {Engine.ComponentType}
	defaultHudIconFilterTvCarrier : {Carrier}

	makeDefaultSelector : function(refRC : ReactRefWrapApiT<Builtin.RendererComponentParam, Builtin.RenderComponentAPI>, selectedEntityRef : ReactRefT<Engine.Entity>, allowStacking? : boolean, filters? : ReactRefT<GameContext.Filters>, invertedSelectionColors? : boolean) : TreeNodeId
	makeDefaultSelectorTooltips : function(selectedEntityRef : ReactRefT<Engine.Entity>) : TreeNodeId
	makeDefaultSelectorIfMouse : function(refRC : ReactRefWrapApiT<Builtin.RendererComponentParam, Builtin.RenderComponentAPI>, selectedEntityRef : ReactRefT<Engine.Entity>, invertedSelectionColors? : boolean) : TreeNodeId
	makeDefaultSelectorTooltipsIfMouse : function(selectedEntityRef : ReactRefT<Engine.Entity>) : TreeNodeId
	DefaultSelectorComp : Recipe<DefaultSelectorCompParams>
	makeDefaultSelectorCombinedFn : function(params : DefaultSelectorCompParams) : function() : TreeNodeId
	InspectorSelector :  Recipe<DefaultSelectorCompParams>
	makeDefaultSelectorAction : function(gameCtx : GameContext, layerConfig? : LayerConfig, horizontalPromptList? : boolean, makeCustomActionDescriptorChild? : (function() : TreeNodeId), invertedSelectionColors? : boolean) : function() : TreeNodeId
	makeDefaultSelectorActionIfMouse : function(gameCtx : GameContext, layerConfig? : LayerConfig, horizontalPromptList? : boolean, makeCustomActionDescriptorChild? : (function() : TreeNodeId), invertedSelectionColors? : boolean) : function() : TreeNodeId

	InspectorTool : ToolReactUtil.DelegatingToolDefinition<InspectorToolParam, InspectorToolParamInternal>
end

recordDef = false
