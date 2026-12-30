recordDef = true

global record MissionOutline
	boundingCircle : function(positions: { { number, number, number } }, extension: number) : MissionInterface.PosRadius
	busStationOutline: function(): PolygonUtil.Polygon
	streetDepotOutline: function(): PolygonUtil.Polygon
	warehouseOutline: function():  PolygonUtil.Polygon
	railStationHeadOutline: function(): PolygonUtil.Polygon
	railStationOutline: function() : PolygonUtil.Polygon
	railDepotOutline: function() : PolygonUtil.Polygon
	cargoStationOutline : function() : PolygonUtil.Polygon
	getPosRadiusFromEntityWithBoundingVolume : function(entity : Engine.Entity, radius : number) : MissionInterface.PosRadius
end

recordDef = false
