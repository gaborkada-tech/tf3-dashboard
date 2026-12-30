recordDef = true

global record IndustryProductivityUtil
	workersTimeIntervalMax : integer

	getIndustryWorkersState : function(Engine.Entity) : IndustriesWorkersState.IndustryState
	isIndustryWorkersBoosted : function(Engine.Entity, numWorkers? : integer) : boolean
	getVisitors : function(Engine.Entity) : {IndustriesWorkersState.IndustryState.Visitor}
	getIndustryProductivity : function(Engine.Entity) : number
	getPersonCapacityPotentialBoost : function(Engine.Entity) : number

	RequiredWorkersFractionForBoost : number
end

recordDef = false
