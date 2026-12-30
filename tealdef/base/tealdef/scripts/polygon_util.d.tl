recordDef = true

global record PolygonUtil
	record Polygon is {Vec2f} end

	transform : function(mat : Mat4f, polygon : Polygon) : Polygon
	makeQuad : function(bottomLeft : Vec2f, topRight : Vec2f) : Polygon
	contains : function(polygon : Polygon, pos : Vec2f) : boolean
	offset : function(polygon : Polygon, offset : number) : Polygon
end

recordDef = false
