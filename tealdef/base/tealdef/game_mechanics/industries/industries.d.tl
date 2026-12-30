recordDef = true

global record IndustriesState
	record FailedExpansion
		triangles : { {Vec2f, Vec2f, Vec2f} }
		tick : integer
	end
	toSpawn : integer
	industryFailedExtensions : { Engine.Entity : FailedExpansion }
	pauseIndustryClosure : boolean
	version : integer
end

global record IndustriesConfig
	extendTimeSpanYears : number
	unusedTimeSpanYears : number
	closureCountdownTimeSpanYears : number
end

recordDef = false
