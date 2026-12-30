recordDef = true

global record CustomEntityUtil
	record MovementData
		velocity : Vec3f
		position : Vec3f
		direction : Vec3f
		distanceToTarget : number
		targetReached : boolean
	end

	convertMatrixToTable : function(Mat4f) : {{number, number, number, number}, {number, number, number, number}, {number, number, number, number}, {number, number, number, number}}
	convertTableToMatrix : function({{number, number, number, number}, {number, number, number, number}, {number, number, number, number}, {number, number, number, number}}) : Mat4f

	spawn : function(string, transf : Mat4f, callback:function(Engine.Entity))
	getTransf : function(entity : Engine.Entity) : Mat4f
	setTransf : function(entity : Engine.Entity, transf:Mat4f)
	destroy : function(entity : Engine.Entity)

	getPos : function(entity : Engine.Entity) : Vec3f
	setPos : function(entity : Engine.Entity, pos:Vec3f)

	findSpawnPoint : function(pos : Vec3f, xyOffset : number, zOffset : number) : Vec3f

	--- Returns a position and direction (pointing inside the map) at the edge of the map that is closest to pos
	-- @param pos the world position for which to find a closest edge position
	-- @param xyOffset the offset from the border of the map for the point (in meters)
	-- @param zOffset the altitude of the point
	-- @return a position and direction
	findSpawnPointClosestOffMap : function(pos : Vec3f, xyOffset : number, zOffset : number) : Vec3f, Vec3f

	approach : function (current : number, target : number, shift : number) : number
	approachVec3f : function(current : Vec3f, target : Vec3f, shift : number) : Vec3f
	approachAngularVec2f : function(current: Vec2f, target : Vec2f, shift : number) : Vec2f
	approachAngularVec3f : function(current: Vec3f, target : Vec3f, shift : number) : Vec3f

	vec2fToYaw : function(v : Vec2f) : number
	yawToVec2f : function(angle : number) : Vec2f

	calcAirshipMovement : function(
		position : Vec3f,
		velocity : Vec3f,
		targetPos : Vec3f,
		minGroundOffset : number,
		minSpeed : number,
		maxSpeed : number,
		acceleration : number,
		steering : number,
		speedLerpMult : number,
		dt : number
	) : MovementData
	applyAirshipMovement : function(entity:Engine.Entity, data : MovementData)

	getModelInstanceList : function(entity : Engine.Entity) : Engine.Component.ModelInstanceList
end

recordDef = false
