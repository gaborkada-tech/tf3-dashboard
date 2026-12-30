recordDef = true

global type Builtin

global record RefFill end

local record ReactStyle end

global interface IRecipeParamWithMeta
	meta : Meta
end

global record TreeNodeId end

global interface IRecipe 
	metamethod __call : function(IRecipe, any) : TreeNodeId
end

global record Recipe0 is IRecipe
	metamethod __call : function(Recipe0) : TreeNodeId
	metamethod __call : function(Recipe0, RefFill) : TreeNodeId
	metamethod __call : function(Recipe0, ReactStyle) : TreeNodeId
	metamethod __call : function(Recipe0, RefFill, ReactStyle) : TreeNodeId
end

global record Recipe<T> is IRecipe
	metamethod __call : function(Recipe<T>, ?T) : TreeNodeId
	metamethod __call : function(Recipe<T>, ?RefFill, ?T) : TreeNodeId
	metamethod __call : function(Recipe<T>, ?ReactStyle, ?T) : TreeNodeId
	metamethod __call : function(Recipe<T>, ?RefFill, ?ReactStyle, ?T) : TreeNodeId
end

global record Recipe2<T, T2> is IRecipe
	metamethod __call : function(Recipe2<T, T2>, T, T2) : TreeNodeId
	metamethod __call : function(Recipe2<T, T2>, RefFill, T, T2) : TreeNodeId
	metamethod __call : function(Recipe2<T, T2>, ReactStyle, T, T2) : TreeNodeId
	metamethod __call : function(Recipe2<T, T2>, RefFill, ReactStyle, T, T2) : TreeNodeId
end

global record Recipe3<T, T2, T3> is IRecipe
	metamethod __call : function(Recipe3<T, T2, T3>, T, T2, T3) : TreeNodeId
	metamethod __call : function(Recipe3<T, T2, T3>, RefFill, T, T2, T3) : TreeNodeId
	metamethod __call : function(Recipe3<T, T2, T3>, ReactStyle, T, T2, T3) : TreeNodeId
	metamethod __call : function(Recipe3<T, T2, T3>, RefFill, ReactStyle, T, T2, T3) : TreeNodeId
end

global record Recipe4<T, T2, T3, T4> is IRecipe
	metamethod __call : function(Recipe4<T, T2, T3, T4>, T, T2, T3, T4) : TreeNodeId
	metamethod __call : function(Recipe4<T, T2, T3, T4>, RefFill, T, T2, T3, T4) : TreeNodeId
	metamethod __call : function(Recipe4<T, T2, T3, T4>, ReactStyle, T, T2, T3, T4) : TreeNodeId
	metamethod __call : function(Recipe4<T, T2, T3, T4>, RefFill, ReactStyle, T, T2, T3, T4) : TreeNodeId
end

global record RecipeWithApi0<Api>
	metamethod __call : function(RecipeWithApi0<Api>) : TreeNodeId
	metamethod __call : function(RecipeWithApi0<Api>, RefFill) : TreeNodeId
	metamethod __call : function(RecipeWithApi0<Api>, ReactStyle) : TreeNodeId
	metamethod __call : function(RecipeWithApi0<Api>, RefFill, ReactStyle) : TreeNodeId
end

global record RecipeWithApi<T, Api> is IRecipe
	metamethod __call : function(RecipeWithApi<T, Api>, T) : TreeNodeId
	metamethod __call : function(RecipeWithApi<T, Api>, RefFill, T) : TreeNodeId
	metamethod __call : function(RecipeWithApi<T, Api>, ReactStyle, T) : TreeNodeId
	metamethod __call : function(RecipeWithApi<T, Api>, RefFill, ReactStyle, T) : TreeNodeId
end

global record RecipeWithApi2<T, T2, Api>
	metamethod __call : function(RecipeWithApi2<T, T2, Api>, T, T2) : TreeNodeId
	metamethod __call : function(RecipeWithApi2<T, T2, Api>, RefFill, T, T2) : TreeNodeId
	metamethod __call : function(RecipeWithApi2<T, T2, Api>, ReactStyle, T, T2) : TreeNodeId
	metamethod __call : function(RecipeWithApi2<T, T2, Api>, RefFill, ReactStyle, T, T2) : TreeNodeId
end

global record RecipeWithApi3<T, T2, T3, Api>
	metamethod __call : function(RecipeWithApi3<T, T2, T3, Api>, T, T2, T3) : TreeNodeId
	metamethod __call : function(RecipeWithApi3<T, T2, T3, Api>, RefFill, T, T2, T3) : TreeNodeId
	metamethod __call : function(RecipeWithApi3<T, T2, T3, Api>, ReactStyle, T, T2, T3) : TreeNodeId
	metamethod __call : function(RecipeWithApi3<T, T2, T3, Api>, RefFill, ReactStyle, T, T2, T3) : TreeNodeId
end

global record ExtensionPoint0
	id : string
end
global record ExtensionPoint<RecipeParam>
	id : string
end
global record WrapperExtensionPoint0<WrappedRecipe>
	wrappedRecipe : WrappedRecipe
	id : string
end
global record WrapperExtensionPoint<WrappedRecipe, RecipeParam>
	wrappedRecipe : WrappedRecipe
	id : string
end

global record Meta
	localKey : string
	id : string
	tag : string
	tooltip : string
	tooltipModifierInputAction : string -- append this IA's key to the tooltip (regardless of what the key currently does)
	tooltipSource : ReactRefWrap
	class : string
	forceFocusable : boolean
	disableFocusableRecursive : boolean
	enabled : boolean
	styleSheet : StyleSheet
	onMouseOver : function(isHovered : boolean)
	onFocusChange : function(hasFocus : boolean)

	--- Callback when "attention" changes.
	--- With "attention" we refer to the node having focus (in gamepad mode) or being hovered with the mouse.
	--- Note that this is not directly tied to :hover pseudo-class (you can have attention even with pseudo-class :active, but :hover would be ruled out by :active)
	onAttention : function(attention : boolean)

	mouseCursorOverride : number

	-- force the node to be fully regenerated (it will lose its state and its UI elements).
	discardNodeIdentity : boolean
end

global record ReactState
	old : function(ReactState) : any
	set : function(ReactState, any)
	transform : function(ReactState, function(any) : any)
	hasExpired : function(ReactState) : boolean
end

global record ReactStateT<T>
	old : function(ReactStateT<T>) : T
	set : function(ReactStateT<T>, T)
	transform : function(ReactStateT<T>, function(T) : T)
	hasExpired : function(ReactStateT<T>) : boolean
end

global record ReactRefT<T>
	get : function(ReactRefT<T>) : T
	set : function(ReactRefT<T>, T)
	transform : function(ReactRefT, function(T) : T)
	hasExpired : function(ReactRefT<T>) : boolean
end

global record ReactRefWrap
	get : function(ReactRefWrap) : ReactNodeRef
	set : function(ReactRefWrap, any)
	transform : function(ReactRefWrap, function(any) : any)
	hasExpired : function(ReactRefWrap) : boolean
end

global record ReactNodeRefT<T>
	focus : function(ReactNodeRefT<T>)
	containsPosition : function(ReactNodeRefT<T>, position : Vec2i) : boolean
	getPosition : function(ReactNodeRefT<T>, gravityX : number, gravityY : number) : Vec2f
	ensureVisible : function(ReactNodeRefT<T>)
	setSelectedRecursive : function(ReactNodeRefT<T>, selected : boolean)
end
global record ReactNodeRefApiT<T, Api>
	getApi : function(ReactNodeRefApiT<T, Api>) : Api
	focus : function(ReactNodeRefApiT<T, Api>)
	containsPosition : function(ReactNodeRefApiT<T, Api>, position : Vec2i) : boolean
	getPosition : function(ReactNodeRefApiT<T, Api>, gravityX : number, gravityY : number) : Vec2f
	getIdentity : function(ReactNodeRefApiT<T, Api>) : integer
	ensureVisible : function(ReactNodeRefApiT<T, Api>)
	setSelectedRecursive : function(ReactNodeRefApiT<T, Api>, selected : boolean)
end
global record ReactNodeRefApi0<Api>
	getApi : function(ReactNodeRefApi0<Api>) : Api
	focus : function(ReactNodeRefApi0<Api>)
	containsPosition : function(ReactNodeRefApi0<Api>, position : Vec2i) : boolean
	getPosition : function(ReactNodeRefApi0<Api>, gravityX : number, gravityY : number) : Vec2f
	getIdentity : function(ReactNodeRefApi0<Api>) : integer
	ensureVisible : function(ReactNodeRefApi0<Api>)
	setSelectedRecursive : function(ReactNodeRefApi0<Api>, selected : boolean)
end

global record ReactRefWrapT<T>
	get : function(ReactRefWrapT<T>) : ReactNodeRefT<T>
	set : function(ReactRefWrapT<T>, ReactNodeRefT<T>)
	transform : function(ReactRefWrapT<T>, function(ReactNodeRefT<T>) : ReactNodeRefT<T>)
	hasExpired : function(ReactRefWrapT<T>) : boolean
end

global record ReactRefWrapApiT<T, Api>
	get : function(ReactRefWrapApiT<T, Api>) : ReactNodeRefApiT<T, Api>
	set : function(ReactRefWrapApiT<T, Api>, ReactNodeRefApiT<T, Api>)
	transform : function(ReactRefWrapApiT<T, Api>, function(ReactNodeRefApiT<T, Api>) : ReactNodeRefApiT<T, Api>)
	hasExpired : function(ReactRefWrapApiT<T, Api>) : boolean
end
global record ReactRefWrapApi0<Api>
	get : function(ReactRefWrapApi0<Api>) : ReactNodeRefApi0<Api>
	set : function(ReactRefWrapApi0<Api>, ReactNodeRefApi0<Api>)
	transform : function(ReactRefWrapApi0<Api>, function(ReactNodeRefApi0<Api>) : ReactNodeRefApi0<Api>)
	hasExpired : function(ReactRefWrapApi0<Api>) : boolean
end

global record ReactNodeRef
	focus : function(ReactNodeRef)
	containsPosition : function(ReactNodeRef, position : Vec2i) : boolean
	getPosition : function(ReactNodeRef, gravityX : number, gravityY : number) : Vec2f
	getIdentity : function(ReactNodeRef) : integer
end

global record ReactStyleParams
	class : string
end

global interface IReactToolDefinition
	name : string
end

global record ReactToolDefinition<P> is IReactToolDefinition
	push : function(Builtin.ToolStackContext<P>, P)
	pop : function(Builtin.ToolStackContext<P>, P)
	shelve : function(Builtin.ToolStackContext<P>, P, shelve : boolean)

	getActiveVariant : function(Builtin.ToolStackContext<P>, P) : string
	getDebugString : function(Builtin.ToolStackContext<P>, P) : string
end

global record DndGrabContext
	addItem : function(itemType : ResName, itemData : any)
end
global record DndDropContext
	--- get filtered items (if filter is set), otherwise same as getAllItems
	getItems : function() : {Gui.DataTransferItem}
	getAllItems : function() : {Gui.DataTransferItem}
	anyMatch : function() : boolean
end
global record DndDragContext
	--- get filtered items
	getItems : function() : {Gui.DataTransferItem}
	--- get all items that are currently being dragged
	getAllItems : function() : {Gui.DataTransferItem}
	--- check if at least one item matches the filter if filter
	anyMatch : function() : boolean
end
global record DragAndDropHandler
	--- return what you started to drag, {} to deny grabbing, nil/false to let parent handle it.
	--- second return value: initial dragging mouse cursor (defaults to gui_react_util.getMouseCursorInteger("Grab"))
	grab : function() : { Gui.DataTransferItem }, integer

	--- optional filter, return true if an item should be accepted. If not set, all items are accepted.
	filter : function(type : ResName, data : any) : boolean
	drop : function(dropContext : DndDropContext) : boolean
	enter : function(dropContext : DndDragContext) : boolean
	exit : function(dropContext : DndDragContext) : boolean
end

global record React
	RegisterRecipe : function(string, function() : TreeNodeId) : Recipe0
	RegisterRecipe : function<T1>(string, function(T1) : TreeNodeId) : Recipe<T1>
	RegisterRecipe : function<T1, T2>(string, function(T1, T2) : TreeNodeId) : Recipe2<T1, T2>
	RegisterRecipe : function<T1, T2, T3>(string, function(T1, T2, T3) : TreeNodeId) : Recipe3<T1, T2, T3>
	RegisterRecipe : function<T1, T2, T3, T4>(string, function(T1, T2, T3, T4) : TreeNodeId) : Recipe4<T1, T2, T3, T4>

	RegisterWrapperRecipe : function<T, Params, WrappedParams>(string,
			Recipe<WrappedParams>,
			(function(T, Params) : TreeNodeId)) : Recipe<T>

	-- register a recipe that is a plugin for a specific extensionPoint
	RegisterPluginRecipe : function(extensionPoint : ExtensionPoint0, name : string, fn : function() : TreeNodeId) : Recipe0
	RegisterPluginRecipe : function<ParamType>(extensionPoint : ExtensionPoint<ParamType>, name : string, fn : function(ParamType) : TreeNodeId) : Recipe<ParamType>
	RegisterPluginRecipe : function<WrappedRecipe>(extensionPoint : WrapperExtensionPoint0<WrappedRecipe>, name : string, fn : function() : TreeNodeId) : Recipe0
	RegisterPluginRecipe : function<WrappedRecipe, ParamType>(extensionPoint : WrapperExtensionPoint<WrappedRecipe, ParamType>, name : string, fn : function(ParamType) : TreeNodeId) : Recipe<ParamType>

	-- register an extensionPoint (its name must be unique, otherwise the call returns nil)
	RegisterExtensionPoint0 : function(modId : string, extensionPointName : string) : ExtensionPoint0
	RegisterExtensionPoint : function<RecipeParam>(modId : string, extensionPointName : string) : ExtensionPoint<RecipeParam>
	RegisterWrapperExtensionPoint0 : function<WrappedRecipe, RecipeParam>(modId : string, extensionPointName : string, wrappedRecipe : WrappedRecipe) : WrapperExtensionPoint<WrappedRecipe, RecipeParam>
	RegisterWrapperExtensionPoint : function<WrappedRecipe, RecipeParam>(modId : string, extensionPointName : string, wrappedRecipe : WrappedRecipe) : WrapperExtensionPoint<WrappedRecipe, RecipeParam>

	-- get all registered plugins for the extensionPoint (returns {} if extensionPoint is nil or otherwise unknown)
	getPlugins : function(extensionPoint? : ExtensionPoint0) : {ReactPlugin0}
	getPlugins : function<RecipeParam>(extensionPoint? : ExtensionPoint<RecipeParam>) : {ReactPlugin<RecipeParam>}
	getPlugins : function<WrappedRecipe>(extensionPoint? : WrapperExtensionPoint0<WrappedRecipe>) : {ReactPlugin0}
	getPlugins : function<WrappedRecipe, RecipeParam>(extensionPoint? : WrapperExtensionPoint<WrappedRecipe, RecipeParam>) : {ReactPlugin<RecipeParam>}

	-- Call the original recipe, ignoring replacement configurations. Note that this will *not* work for builtins.
	CallOriginalRecipe : function(possiblyReplaced : Recipe0) : TreeNodeId
	CallOriginalRecipe : function<Api>(possiblyReplaced : RecipeWithApi0<Api>) : TreeNodeId
	CallOriginalRecipe : function<RecipeParam>(possiblyReplaced : Recipe<RecipeParam>, params : RecipeParam) : TreeNodeId
	CallOriginalRecipe : function<RecipeParam, Api>(possiblyReplaced : RecipeWithApi<RecipeParam, Api>, params : RecipeParam) : TreeNodeId
	CallOriginalRecipe : function<RecipeParam, UserParam>(possiblyReplaced : Recipe2<RecipeParam, UserParam>, params : RecipeParam, userParam : UserParam) : TreeNodeId

	RegisterTool : function<P>(toolDef : ReactToolDefinition<P>) : ReactToolDefinition<P>

	GetRecipeId : function(IRecipe) : number
	GetRecipeName : function<T>(Recipe<T>) : string -- for debugging, as name is not necessarily unique

	useState : function(?any) : ReactState
	useState : function<T>(?T) : ReactStateT<T>
	useStateLazy : function<T>(function() : T) : ReactStateT<T>

	-- Create a State that is automatically updated when the source changes.
	-- Note: Mirroring a ref into a state allows you leverage state's auto-update.
	--       Otherwise, you might need to either read the ref in onStep, or make it a full-fledged State to force child updates.
	useMirrorState : function<T>(sourceRef : ReactRefT<T>) : ReactStateT<T>
	useMirrorState : function<T>(sourceState : ReactStateT<T>) : ReactStateT<T>
	useDependentState : function<D, S>(sourceRef : ReactRefT<S>, transform : function(curDependent : D, source : S) : D) : ReactStateT<D>
	useDependentState : function<D, S>(sourceState : ReactStateT<S>, transform : function(curDependent : D, source : S) : D) : ReactStateT<D>

	onStep : function(function())
	onStepTimer : function(function(), intervalSeconds? : number, jitter? : boolean)  -- jitter: true by default

	-- Act if step mode has changed (due to writing into useChildPauseModes()'s result)
	-- Normally only used by builtins, e.g. builtin.TabWidgetChild to pause steps of invisible tab content
	onPausedChange : function(function(paused : boolean)) -- note: current implementation calls this at least once even if mode did not change
	useChildPausedModes : function(paused : {integer : boolean}) : ReactRefWrapT<{integer : boolean}> -- Create a ref where you can store map childIndex->childPaused

	onEvent : function(filterForEventName : string, function(string, any))

	useSelfRef : function() : ReactRefWrap

	useRef : function<T>(?T) : ReactRefT<T>
	useRefLazy : function<T>(function() : T) : ReactRefT<T>

	useMirrorRef : function<T>(ReactStateT<T>) : ReactRefT<T>
	useMirrorRef : function<T>(ReactRefT<T>) : ReactRefT<T>
	useDependentRef : function<D, S>(sourceRef : ReactRefT<S>, transform : function(curDependent : D, source : S) : D) : ReactRefT<D>
	useDependentRef : function<D, S>(sourceState : ReactStateT<S>, transform : function(curDependent : D, source : S) : D) : ReactRefT<D>

	useNodeRef : function() : ReactRefWrap
	useNodeRef : function<T>(Recipe<T>) : ReactRefWrapT<T>
	useNodeRef : function<T, Api>(RecipeWithApi<T, Api>) : ReactRefWrapApiT<T, Api>
	useNodeRef : function<Api>(RecipeWithApi0<Api>) : ReactRefWrapApi0<Api>

	ref : function<T, Api>(ReactRefWrapApiT<T, Api>) : RefFill
	ref : function<T>(ReactRefWrapT<T>) : RefFill
	ref : function<Api>(ReactRefWrapApi0<Api>) : RefFill
	ref : function(ReactRefWrap) : RefFill

	ref : function<T, Api>({ReactRefWrapApiT<T, Api>}) : RefFill
	ref : function<T>({ReactRefWrapT<T>}) : RefFill
	ref : function<Api>({ReactRefWrapApi0<Api>}) : RefFill
	ref : function({ReactRefWrap}) : RefFill

	findOldChildByLocalKey : function(string) : TreeNodeId

	onMount : function(function(any))
	onUnmount : function(function(any))
	onMouseEvent : function(function(Gui.Mouse.Event) : boolean)
	onDragAndDrop : function(handlers : DragAndDropHandler)

	style : function(ReactStyleParams) : ReactStyle

	record IaHandler
		handlerFn : function(Gui.InputAction.InvokeData) -- note: invokeData is nil if acceptRepeatedPresses == true
		isEnabledFn : function() : boolean
		promptTextOverride : string
		mode : integer -- 0: default, 1: auto keyrepeat, 2: get called with InputAction.InvokeData for all events (including keyrelease)
	end
	record IaForward

	end

	useInputAction : function(string, IaHandler)
	useInputAction : function(string, IaForward)

	iaHandler : function(action : function(), isEnabled? : function() : (boolean | Gui.InputAction.InputActionState), 
		buttonPromptTextOverride? : string, acceptRepeatedPresses? : boolean, isActive? : boolean) : IaHandler
	iaHandlerExtended : function(action : function(Gui.InputAction.InvokeData), 
		isEnabled? : function() : (boolean|Gui.InputAction.InputActionState), buttonPromptTextOverride? : string, isActive? : boolean) : IaHandler
	iaForward : function(ReactRefWrap, ?string) : IaForward
	iaForward : function<T>(ReactRefWrapT<T>, ?string) : IaForward
	iaForward : function<T, Api>(ReactRefWrapApiT<T, Api>, ?string) : IaForward
	iaForward : function<Api>(ReactRefWrapApi0<Api>, ?string) : IaForward

	provideApi : function(any)

	-- Deprecated, will be replaced by ToolStack. Returns selfRef that can be passed in setActiveOwner()
	-- useAction and setActiveOwner are for internal use only!
	useAction : function(rcRef : ReactRefWrapT<Builtin.RendererComponentParam>, actionFn? : (function() : TreeNodeId), key2? : string) : ReactRefWrap
	useAction : function(rcRef : ReactRefWrapApiT<Builtin.RendererComponentParam, Builtin.RenderComponentAPI>, actionFn? : (function() : TreeNodeId), key2? : string) : ReactRefWrap
	setActiveOwner : function (actionUser : ReactRefWrap)

	setDisableFocusable : function(boolean)
	setForceFocusable : function(boolean)
	setIndicateSelectionWithMouseHoverOnly : function(boolean)
	setRestrictMouseFocus : function(boolean)
	setMouseTransparent : function(boolean)
	setLightweight : function(boolean)
	setClipContent : function(boolean) -- use with care: special animation cases only, otherwise it might mess with the "natural" gui behaviour
	setStyleClasses : function(string, string...)

	setPreferredFocusChild : function<T, Api>(ReactRefWrapApiT<T, Api>)
	setPreferredFocusChild : function<T>(ReactRefWrapT<T>)
	setPreferredFocusChild : function<Api>(ReactRefWrapApi0<Api>)
	setPreferredFocusChild : function(ReactRefWrap)

	iaFocusTraversal : function(horizontal : boolean, forward : boolean, allowBubbleUp? : boolean) : IaHandler

	fireEvent : function(source : ReactRefWrap, name : string, param? : any)
	fireEvent : function<T>(source : ReactRefWrapT<T>, name : string, param? : any)
	fireEvent : function<T, Api>(source : ReactRefWrapApiT<T, Api>, name : string, param? : any)

	getCurrentRecipeName : function() : string
	getCurrentRecipeId : function() : integer

	enqueueDeferredStep : function(fn : function(), debugScope : string) -- call this function with restricted api, in parallel to rendering preparations
	enqueueJoin : function(fn : function(), debugScope : string) -- call this function on main thread after all parallelized react things are complete
	enqueueParallel : function<ParamT>(useFnName : string, useFnParams : ParamT, join : function(workItemResult : any, useFnParams : ParamT)) -- computes result in another thread via useFn(useFnName)(...) and applies it via enqueueJoin(result, ...)
end

global record ReactPluginDesc
	filePath : ResName
	condition : ResName
	order : number
end

global record ReactPlugin0
	recipe : Recipe0
	order : number
	condition : function() : boolean
end
global record ReactPlugin<RecipeParam>
	recipe : Recipe<RecipeParam>
	order : number
	condition : function(RecipeParam) : boolean
end

global record ReactReplacementApi
	-- delegate all calls to the original recipe to the replacement
	-- Remember that the replacement must be fully compatible, e.g. if the original provides an Api, the replacement must provide the same one!
	ReplaceRecipe : function<RecipeType>(originalRecipe : RecipeType, replacement : RecipeType)
end

global record ReactReplacementConfigDesc
	filePath : ResName
	doReplaceFn : string -- name of the function in the above .script.tl
	order : number
end

global record ReactReplacementConfig
	-- the function that actually triggers the replacement (takes a callback to tell react what to exactly replace)
	doReplaceFn : function(replacementApi : ReactReplacementApi)
	order : number
end

recordDef = false
