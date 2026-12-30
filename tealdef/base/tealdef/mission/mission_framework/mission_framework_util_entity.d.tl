recordDef = true

global record MissionFrameworkUtilEntity
	setPlayer : function(Engine.Entity, Engine.Entity)
	setPlayerForBaseEdge : function(Engine.Entity, Engine.Entity)
	setPlayerForConstruction : function(Engine.Entity, Engine.Entity)
	setPlayerForAnyEntity : function(Engine.Entity, Engine.Entity)
	upgradeConstruction : function(Engine.Entity, table, string, string)
	buildConstruction : function(table, string, Mat4f, string, function(Engine.Entity))
	bulldoze : function(Engine.Entity)
end

recordDef = false
