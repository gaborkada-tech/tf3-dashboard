recordDef = true

global record ColliderUtilSerialized
	record Collider
		enum Type
			--- No collider shape
			"NONE"
			--- Box-shaped collider
			"BOX"
			--- Cylinder-shaped collider
			"CYLINDER"
			--- Point cloud collider
			"POINT_CLOUD"
		end

		record Params
			--- Half-extents of the box or cylinder (x, y, z)
			halfExtents : Vec3Serialized.Table3
			--- Points used for a point cloud collider
			points : {Vec3Serialized.Table3}
		end

		type : Type
		--- Transform matrix of collider
		transf : Mat4Serialized.Mat4
		--- Shape parameters of collider
		params : Params
	end

	enum Direction
		--- Along the X axis
		"X"
		--- Along the Y axis
		"Y"
	end

	--- Create a box collider.
	-- @param center center position of the box
	-- @param halfExtents half-extents along each axis
	-- @return box collider
	createBox : function(center : Vec3Serialized.Vec3, halfExtents : Vec3Serialized.Vec3) : Collider
	--- Create a cylinder collider.
	-- @param direction axis direction of the cylinder, default (nil) is z-direction
	-- @param center center position of the cylinder, default (nil) is origin
	-- @param halfExtents half-extents along each axis, default (nil) is none
	-- @return cylinder collider
	createCylinder : function(direction? : ColliderUtilSerialized.Direction, center? : Vec3Serialized.Vec3, halfExtents? : Vec3Serialized.Vec3) : Collider
	--- Create a point cloud collider.
	-- @param points list of points forming the cloud
	-- @return point cloud collider
	createPointCloud : function(points : {Vec3Serialized.Vec3}) : Collider

	--- Extrude a list of points by offsetting them along the z-direction. Each point is hence added twice once with offset1 and once with offset2.
	-- @param points input points to extrude
	-- @param offset1 offset for first set of extruded points
	-- @param offset2 offset for second set of extruded points
	-- @return extruded point list
	extrudePoints : function(points : {Vec3Serialized.Vec3}, offset1 : number, offset2 : number) : {Vec3Serialized.Vec3}
end

recordDef = false
