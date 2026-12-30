recordDef = true

global record StreetUtilSerialized
	type Edge = {Vec3Serialized.Table3, Vec3Serialized.Table3, string}

	--- Calculate the scale factor for a street segment based on distance and angle.
	-- @param dist distance between endpoints
	-- @param angle angle between tangents in radians
	-- @return scale factor
	calcScale : function(dist : number, angle : number) : number

	--- Add a straight edge between two points.
	-- @param edges edge list to append to
	-- @param p0 start position
	-- @param p1 end position
	addStraightEdge : function(edges : {Edge}, p0 : Vec3Serialized.Vec3, p1 : Vec3Serialized.Vec3,
		tag0? : string, tag1? : string)
	--- Add a ramp edge with slope 0 at both endpoints.
	-- @param edges edge list to append to
	-- @param p0 start position
	-- @param p1 end position
	addRamp : function(edges : {Edge}, p0 : Vec3Serialized.Vec3, p1 : Vec3Serialized.Vec3,
		tag0? : string, tag1? : string)
	--- Add an edge with explicit tangents at both endpoints.
	-- @param edges edge list to append to
	-- @param p0 start position
	-- @param p1 end position
	-- @param t0 tangent at start
	-- @param t1 tangent at end
	addEdge : function(edges : {Edge}, p0 : Vec3Serialized.Vec3, p1 : Vec3Serialized.Vec3, 
		t0 : Vec3Serialized.Vec3, t1 : Vec3Serialized.Vec3, 
		tag0? : string, tag1? : string)
	--- Add an edge with automatically computed tangents.
	-- @param edges edge list to append to
	-- @param p0 start position
	-- @param p1 end position
	-- @param t0 tangent hint at start
	-- @param t1 tangent hint at end
	addEdgeAutoTangents : function(edges : {Edge}, p0 : Vec3Serialized.Vec3, p1 : Vec3Serialized.Vec3, 
		t0 : Vec3Serialized.Vec3, t1 : Vec3Serialized.Vec3, 
		tag0? : string, tag1? : string)

	--- Get indices of all nodes in the edge list as free (unconnected) node indices (0-based).
	-- @param edges edge list
	-- @return list of free node indices
	freeAllNodes : function(edges : {Edge}) : {integer}
end

recordDef = false
