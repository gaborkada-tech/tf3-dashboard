recordDef = true

global record SubventionsGui
	makeSubventionWindowContent : function(
		tagPrefix : string,
		nonEntity : string,
		gameCtx : GameContext,
		isMapEditor : boolean,
		isSandboxMode : boolean,
		setActionFnAndProxy : {function(actionFn? : (function() : TreeNodeId), key2? : string), any},
		closeFnAndProxy : {function(), any},
		extraParam : any)
		 : ViewManager.MakeEntityWindowResult
end

recordDef = false
