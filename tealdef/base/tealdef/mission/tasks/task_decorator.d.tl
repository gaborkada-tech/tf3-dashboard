recordDef = true

global record TaskDecorator
	decorate : function<S, P, GS, GP>(task : MissionInterface.TaskScript<S, P>, decorator : MissionInterface.TaskScript<DecoratorState<S, GS>, DecoratorParam<P, GP>>) : MissionInterface.TaskScript<DecoratorState<S, GS>, DecoratorParam<P, GP>>
end

global record DecoratorState<SpecificState, DecoratorSpecificState>
	taskState : SpecificState
	decoratorState : DecoratorSpecificState
end

global record DecoratorParam<TaskSpecificParam, DecoratorSpecificParam>
	taskParam : TaskSpecificParam
	decoratorParam : DecoratorSpecificParam
end

recordDef = false
