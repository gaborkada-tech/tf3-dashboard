recordDef = true

global record Mat4Serialized
	record Mat4 is {number} -- 16 entries, column major
		metamethod __add : function(m1 : Mat4, m2 : Mat4) : Mat4
		metamethod __sub : function(m1 : Mat4, m2 : Mat4) : Mat4
		metamethod __mul : function(m1 : Mat4, m2 : Mat4) : Mat4
	end

	new : function(col1 : Vec4Serialized.Vec4, col2 : Vec4Serialized.Vec4, col3 : Vec4Serialized.Vec4, col4 : Vec4Serialized.Vec4) : Mat4
	identity : function() : Mat4

	add : function(m1 : Mat4, m2 : Mat4) : Mat4
	sub : function(m1 : Mat4, m2 : Mat4) : Mat4
	mul : function(m1 : Mat4, m2 : Mat4) : Mat4

	--- General matrix-vector multiplication.
	-- @param m matrix
	-- @param v vector
	-- @return resulting vector
	gemv : function(m : Mat4, v : Vec4Serialized.Vec4) : Vec4Serialized.Vec4

	--- Multiply the y coordinate of each column with -1.
	-- @param m matrix
	-- @return matrix with Y flipped
	flipY : function(m : Mat4) : Mat4
	--- Create translation matrix from a translation vector.
	-- @param t translation vector
	-- @return translation matrix
	transl : function(t : Vec3Serialized.Vec3) : Mat4
	--- Create scale matrix.
	-- @param t scale vector
	-- @return scale matrix
	scale : function(t : Vec3Serialized.Vec3) : Mat4
	--- Create rotation matrix for the rotation around Z axis.
	-- @param rotZ rotation angle in radians
	-- @return rotation matrix
	rotZ : function(rotZ : number) : Mat4
	--- Create rotation matrix for the rotation around Y axis.
	-- @param rotY rotation angle in radians
	-- @return rotation matrix
	rotY : function(rotY : number) : Mat4
	--- Create rotation matrix around X axis.
	-- @param rotX rotation angle in radians
	-- @return rotation matrix
	rotX : function(rotX : number) : Mat4

	--- Create matrix who has rotation around Z and translation
	-- @param rotZ rotation angle
	-- @param transl translation vector
	-- @return combined matrix
	rotZTransl : function(rotZ : number, transl : Vec3Serialized.Vec3) : Mat4
	--- Create matrix for ZYX rotations and translation.
	-- @param rot rotation vector (x is rotZ, y is rotY, z is rotX) and performed in this order
	-- @param transl translation vector
	-- @return combined matrix
	rotZYXTransl : function(rot : Vec3Serialized.Vec3, transl : Vec3Serialized.Vec3) : Mat4
	--- Create a matrix for ZY rotations and translation.
	-- @param rot rotation vector (x is rotZ, y is rotY, z is unused) and performed in this order
	-- @param transl translation vector
	-- @return combined matrix
	rotZYTransl : function(rot : Vec3Serialized.Vec3, transl : Vec3Serialized.Vec3) : Mat4
	--- Create matrix for rotation around Y with a center specified and a translation.
	-- @param rotY rotation angle
	-- @param cnt center point
	-- @param transl translation vector
	-- @return combined matrix
	rotYCntTransl : function(rotY : number, cnt : Vec3Serialized.Vec3, transl : Vec3Serialized.Vec3) : Mat4

	--- Create a matrix for ZY rotations.
	-- @param rot rotation vector (x is rotZ, y is rotY, z is unused) and performed in this order
	-- @return rotation matrix
	rotZY : function(rot : Vec3Serialized.Vec3) : Mat4

	--- Create matrix for (homogenous) scaling, rotation around Z, and translation.
	-- @param scale scale factor
	-- @param rotZ rotation angle
	-- @param transl translation vector
	-- @return combined matrix
	scaleRotZTransl : function(scale : number, rotZ : number, transl : Vec3Serialized.Vec3) : Mat4
	--- Create matrix for (inhomogenous) scaling, rotation around Z, and translation.
	-- @param scale scale vector
	-- @param rotZ rotation angle
	-- @param transl translation vector
	-- @return combined matrix
	scaleXYZRotZTransl : function(scale : Vec3Serialized.Vec3, rotZ : number, transl : Vec3Serialized.Vec3) : Mat4
	--- Create matrix for (inhomogenous) scaling, ZYX rotations and translation.
	-- @param scale scale vector
	-- @param rot rotation vector (x is rotZ, y is rotY, z is rotX) and performed in this order
	-- @param transl translation vector
	-- @return combined matrix
	scaleRotZYXTransl : function(scale : Vec3Serialized.Vec3, rot : Vec3Serialized.Vec3, transl : Vec3Serialized.Vec3) : Mat4

	--- Extract translation vector from matrix.
	-- @param m matrix
	-- @return translation vector
	getTransl : function(m : Mat4) : Vec3Serialized.Vec3

	--- Convert matrix to a string representation.
	-- @param v matrix
	-- @return string representation
	print : function(v : Mat4) : string
end

recordDef = false
