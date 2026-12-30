recordDef = true

global record MissionPathfindingUtil
	getNodesForEntity : function(entity : Engine.Entity) : {NodeId}
	findPathEntityToEntity : function(entity1 : Engine.Entity, entity2 : Engine.Entity, transportModes : {api.type.enum.TransportMode}) : {{EdgeId, boolean}}
	findPathEntityToCircle : function(entity1 : Engine.Entity, position : api.type.Vec2f, radius : number, transportModes : {api.type.enum.TransportMode}) : {{EdgeId, boolean}}
end

recordDef = false
