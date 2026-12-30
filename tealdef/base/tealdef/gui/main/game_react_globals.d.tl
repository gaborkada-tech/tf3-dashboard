recordDef = true

global record GameReactGlobals
	getDefaultRendererComponent : function() : ReactRefWrapApiT<Builtin.RendererComponentParam, Builtin.RenderComponentAPI>
	getDefaultWindowContainer : function() : ReactRefWrapApiT<Builtin.WindowContainerDelegateParam, Builtin.WindowAPI>
	getDefaultToolStack : function() : ReactRefWrapApiT<Builtin.ToolStackParam, Builtin.ToolStackAPI>
	getDefaultWindowApi : function() : Builtin.WindowAPI
	getDefaultToolStackApi : function() : Builtin.ToolStackAPI
	getDisableFeatures : function() : { DisableFeatures : boolean }
end


recordDef = false
