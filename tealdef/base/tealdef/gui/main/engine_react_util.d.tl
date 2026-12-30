recordDef = true

global record EngineReactUtil
	useStepStateMulti : function<StateTypeT, CommandDataT is ICommandData>(
			getFromEngine : (function(old? : StateTypeT) : StateTypeT),
			makeCommands? : (function(StateTypeT) : {{Command<CommandDataT>, function(cmdData : CommandDataT, success : boolean, affectedEntities : {{Engine.Entity, Engine.Revision}})}}),
			stateEqualsFn? : (function(StateTypeT, StateTypeT) : boolean),
			onChange? : function(now : StateTypeT, old : StateTypeT, commit: boolean),
			once? : boolean)
				: (ReactStateT<StateTypeT>, function(type : StateTypeT, cmd? : Command<CommandDataT>, callback? : function(cmdData : CommandDataT, success : boolean, affectedEntites : {{Engine.Entity, Engine.Revision}}))) -- react state, commit fn

	useStepState : function<StateTypeT, CommandDataT is ICommandData>(
			getFromEngine : (function(old? : StateTypeT) : StateTypeT),
			makeCommand? : (function(StateTypeT) : Command<CommandDataT>, (function(CommandDataT, boolean, {{Engine.Entity, Engine.Revision}}))),
			stateEqualsFn? : (function(typeA : StateTypeT, typeB : StateTypeT) : boolean),
			onChange? : function(now : StateTypeT, old : StateTypeT, commit : boolean),
			once? : boolean)
				: (ReactStateT<StateTypeT>, function(type : StateTypeT, cmd? : Command<CommandDataT>, callback? : function(cmdData : CommandDataT, success : boolean, affectedEntites : {{Engine.Entity, Engine.Revision}}))) -- react state, commit fn

	useStepStateTimer : function<StateTypeT>(
			getFromEngine : (function(old? : StateTypeT) : StateTypeT),
			interval? : number, 
			stateEqualsFn? : (function(typeA : StateTypeT, typeB : StateTypeT) : boolean))
				: ReactStateT<StateTypeT> -- react state

	useStepStateTimerWithCommit : function<StateTypeT, CommandDataT is ICommandData>(
			getFromEngine : (function(old? : StateTypeT) : StateTypeT),
			interval? : number, 
			makeCommand? : (function(StateTypeT) : Command<CommandDataT>, (function(CommandDataT, boolean, {{Engine.Entity, Engine.Revision}}))),
			stateEqualsFn? : (function(typeA : StateTypeT, typeB : StateTypeT) : boolean),
			onChange? : function(now : StateTypeT, old : StateTypeT, commit : boolean),
			once? : boolean)
				: (ReactStateT<StateTypeT>, function(type : StateTypeT, cmd? : Command<CommandDataT>, callback? : function(cmdData : CommandDataT, success : boolean, affectedEntites : {{Engine.Entity, Engine.Revision}}))) -- react state, commit fn

	-- make state that will update each step but in another thread. The result is finalize()d in the main thread and the resulting dirty state is applied next frame.
	useStepStateParallel : function<StateTypeT, ParamT, WorkItemResultT, CommandDataT is ICommandData>(
		useFnName : string,
		useFnParams : ParamT,
		finalize : (function(result : WorkItemResultT, useFnParams : ParamT, old? : StateTypeT) : StateTypeT),
		makeCommand? : (function(StateTypeT) : Command<CommandDataT>, (function(CommandDataT, boolean, {{Engine.Entity, Engine.Revision}}))),
		stateEqualsFn? : (function(StateTypeT, StateTypeT) : boolean),
		onChange? : (function(now : StateTypeT, old : StateTypeT, commit : boolean)),
		once? : boolean)
			: (ReactStateT<StateTypeT>, function(type : StateTypeT, cmd? : Command<CommandDataT>, callback? : function(cmdData : CommandDataT, success : boolean, affectedEntites : {{Engine.Entity, Engine.Revision}}))) -- react state, commit fn

	-- make state that will update each step but in another thread. The resulting dirty state is applied next frame.
	useStepStateParallelSimple : function<StateTypeT, ParamT>(useFnName : string, useFnParams : ParamT, stateEqualsFn? : (function(StateTypeT, StateTypeT)))
			: (ReactStateT<StateTypeT>, function(type : StateTypeT, cmd? : Command<ICommandData>, callback? : function(cmdData : ICommandData, success : boolean, affectedEntites : {{Engine.Entity, Engine.Revision}}))) -- react state, commit fn

	useDummyStepState : function()
end

recordDef = false
