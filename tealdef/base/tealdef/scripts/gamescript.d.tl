recordDef = true

global record CalcTicketPriceEvent
	vehicleEntity : Engine.Entity
	lineEntity : Engine.Entity
	simEntity : Engine.Entity
	basePrice : number
	distance : number
end

global record CalcTicketPriceCargoEvent
	vehicleEntity : Engine.Entity
	lineEntity : Engine.Entity
	simEntity : Engine.Entity
	stockListEntity : Engine.Entity
	basePrice : number
	distance : number
end

-- global record CompletedLineUsage
-- 	simEntity : Engine.Entity
-- end

global record StartedLineUsage
	entities : {{Engine.Entity, Engine.Entity}}
end

global record ArriveAtStop
	vehicleEntity : Engine.Entity
	lineEntity : Engine.Entity
	stopIndex : integer
	lastStopIndex : integer
end

global record EventData<T, U>
	param : T
	result : U
end

global record GameScriptState<T>
	get : function(GameScriptState<T>) : T
	get_native : function(GameScriptState<T>) : NativeLuaTable
	set : function(GameScriptState<T>, T)
	set_native : function(GameScriptState<T>, NativeLuaTable)
	hasEventSubscriptions : function(GameScriptState<T>) : boolean
	subscribeToAllEvents : function(GameScriptState<T>)
	subscribeToNoEvents : function(GameScriptState<T>)
	subscribeToEvent : function(GameScriptState<T>, string)
end

global record GameScriptStateReadOnly<T>
	get : function(GameScriptStateReadOnly<T>) : T
end

global record GameScript<T>
	update : function(userParams : table, state : GameScriptState<T>, dt : number) : any
	postUpdate : function(userParams : table, state : GameScriptState<T>, dt : number, updateResult : any)
	handleEvent : function(userParams : table, state : GameScriptState<T>, src : string, id : string, name : string, param : any) : any
end

global record GameScriptWithGui<StateT, GuiStateT>
	update : function(userParams : table, state : GameScriptState<StateT>, dt : number) : any
	postUpdate : function(userParams : table, state : GameScriptState<StateT>, dt : number, updateResult : any)
	handleEvent : function(userParams : table, state : GameScriptState<StateT>, src : string, id : string, name : string, param : any) : any

	guiUpdate : function(userParams : table, state : GameScriptStateReadOnly<StateT>, guiState : GameScriptState<GuiStateT>)
	guiHandleEvent : function(userParams : table, state : GameScriptStateReadOnly<StateT>, guiState : GameScriptState<GuiStateT>,
			src : string, id : string, name : string, param : any) : any
end

recordDef = false
