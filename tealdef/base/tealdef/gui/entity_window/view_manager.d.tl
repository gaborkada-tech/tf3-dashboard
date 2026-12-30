recordDef = true

global interface IEntityWindowParam
	meta : Meta

	--- The entity which the window is displaying (mutually exclusive with keyNonEntity)
	keyEntity : Engine.Entity
	replacedEntity : Engine.Entity
	--- Special case where EntityWindow tool is used for non-entities (mutually exclusive with keyEntity)
	keyNonEntity : string

	gameCtx : GameContext
	simple : boolean
	isMapEditor : boolean
	isSandboxMode : boolean
	setActionFn : function(actionFn? : (function() : TreeNodeId), key2? : string)
	setActionFn_compareProxy : any
	closeFn : function()
	closeFn_compareProxy : any
end

global record SetActionFnAndProxy<T>
	fn : function(actionFn? : (function() : TreeNodeId), key2? : string)
	proxy : any
end

global record ConstructionWindowParam is IEntityWindowParam
	record ConData
		entity : Engine.Entity
		name : string
		description : string
		subconstructionIndex : integer
		sortKey : integer
		customTabData : ViewManager.MakeEntityWindowResult
	end

	initialSubconstruction : Engine.Entity

	customTabs : {ConData}
	filter : function(Engine.Entity) : boolean
end

global record ViewManager
	record MakeEntityWindowResult
		recipe : Recipe<IEntityWindowParam>
		builtin : Recipe<Builtin.ICompParam>

		--- parameter used only as argument to the recipe (i.e. you can put a subclass here and downcast inside the recipe)
		param : IEntityWindowParam

		replacedEntity : Engine.Entity
		autoCloseCondition : function() : boolean
		autoCloseCondition_compareProxy : any
		fallbackTitle : string
		locate : function()
		locate_compareProxy : any
	end
	
	record MakeEntityWindowContentFn
		makeEntityWindowContent : function(
			entity : Engine.Entity,
			gameCtx : GameContext,
			isMapEditor : boolean,
			isSandboxMode : boolean,
			skipConstruction : boolean,
			setActionFnAndProxy : {function(actionFn? : (function() : TreeNodeId), key2? : string), any},
			entityRevisionCloseConditionAndProxy : ({(function() : boolean), any}),
			closeFnAndProxy : {function(), any},
			filter? : (function(Engine.Entity) : boolean), replacedEntity? : Engine.Entity
		) : MakeEntityWindowResult
		
		ConstructionWindow : Recipe<IEntityWindowParam>

		makeSetActionFnWithCombinedKey : function<T>(recipe : Recipe<T>, 
			innerSetActionFnAndProxy : {function(actionFn? : (function() : TreeNodeId), key2? : string), any}) : SetActionFnAndProxy<T>
	end

	record MakeNonEntityWindowContentFn
		makeNonEntityWindowContent : function(
			nonEntity : string,
			gameCtx : GameContext,
			isMapEditor : boolean,
			isSandboxMode : boolean,
			setActionFnAndProxy : {function(actionFn? : (function() : TreeNodeId), key2? : string), any},
			closeFnAndProxy : {function(), any},
			extraParam : any) : MakeEntityWindowResult
	end

	record EntityWindowState
		revision : Engine.Revision
		pinned : boolean
		handoverToPinned : boolean
		extraParam : any
		actionFn : function() : TreeNodeId
		actionFnKey : string
	end
	
	record ViewManagerParam
		refRc : ReactNodeRefApiT<Builtin.RendererComponent>
		gameCtx : GameContext
		isMapEditor : boolean
		isSandboxMode : boolean
	
		record SharedState
			openEntityWindows : {(Engine.Entity | string) : EntityWindowState}
			activeEntityWindow : (Engine.Entity | string)
			windowOrder : {(Engine.Entity | string)}
			forceBlink : boolean
		end
		-- these need to be owned by the parent
		sharedStateRef : ReactRefT<SharedState>
	end
	ViewManager : Recipe<ViewManagerParam>

	-- get the EntityDetailsTool + parameters to be used for the special case of it being the default tool
	getEntityDetailsDefaultTool : function(gameCtx : GameContext, isMapEditor : boolean, isSandboxMode : boolean, sharedStateRef : ReactRefT<ViewManager.ViewManagerParam.SharedState>) : ReactToolDefinition<any>, any
end

recordDef = false
