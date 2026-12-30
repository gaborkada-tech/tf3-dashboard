recordDef = true

global record MissionTaskBuildConstructionVariant is MissionInterface.TaskScript<MissionTaskBuildConstructionVariant.State, MissionTaskBuildConstructionVariant.Params>
	record Params
		areas : {MissionInterface.PosRadius}
		getAreas : function() : {MissionInterface.PosRadius}
		getPolygonAreas : function() : {PolygonUtil.Polygon}
		conFiles : {ResName}
		checkFn : function(entity : Engine.Entity) : boolean
		customCheckFn : function() : {Engine.Entity}
		minCount : integer
		dontDraw : boolean
	end
	record State
		resultEntities : {Engine.Entity}
	end
end

recordDef = false
