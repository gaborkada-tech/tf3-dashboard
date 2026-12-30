recordDef = true

global record TransferOwnershipUtil
	spawnAiPlayer : function(callback : function(Engine.Entity))
	transferLineEntities : function(entity : Engine.Entity, targetPlayer : Engine.Entity)
	transferEntity : function(entity : Engine.Entity, targetPlayer : Engine.Entity)
end

recordDef = false
