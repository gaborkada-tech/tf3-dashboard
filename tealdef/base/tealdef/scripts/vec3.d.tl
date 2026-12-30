recordDef = true

global record Vec3iSerialized
	record Vec3i
		x : integer
		y : integer
		z : integer
	end
end

global record Vec3Serialized
	record Table3 is {number} end -- of lenght 3

	record Vec3
		x : number
		y : number
		z : number

		metamethod __add : function(v1 : Vec3, v2 : Vec3) : Vec3
		metamethod __sub : function(v1 : Vec3, v2 : Vec3) : Vec3
		metamethod __mul : function(f : number, v : Vec3) : Vec3
		metamethod __div : function(v : Vec3, d : number) : Vec3
	end

	new : function(x : number, y : number, z : number) : Vec3
	degToRad : function(dx : number, dy : number, dz : number) : Vec3

	add : function(v1 : Vec3, v2 : Vec3) : Vec3
	sub : function(v1 : Vec3, v2 : Vec3) : Vec3
	mul : function(f : number, v : Vec3) : Vec3
	div : function(v : Vec3, d : number) : Vec3

	dot : function(v1 : Vec3, v2 : Vec3) : number
	cross : function(v1 : Vec3, v2 : Vec3) : Vec3

	--- Get the length (magnitude) of the vector.
	-- @param v vector
	-- @return length of the vector
	length : function(v : Vec3) : number
	--- Get the distance between two vectors.
	-- @param v1 first vector
	-- @param v2 second vector
	-- @return distance between the vectors
	distance : function(v1 : Vec3, v2 : Vec3) : number
	--- Get the squared distance between two vectors.
	-- @param v1 first vector
	-- @param v2 second vector
	-- @return squared distance between the vectors
	distance2 : function(v1 : Vec3, v2 : Vec3) : number

	--- Normalize the vector (make it unit length).
	-- @param v vector to normalize
	-- @return normalized vector
	normalize : function(v : Vec3) : Vec3
	--- Normalize the vector with a fallback if zero length.
	-- @param v vector to normalize
	-- @param f fallback vector
	-- @return normalized vector or fallback
	normalizeWithFallback : function(v : Vec3, f : Vec3) : Vec3
	
	--- Get the angle between two unit vectors.
	-- @param v1 first unit vector
	-- @param v2 second unit vector
	-- @return angle in radians
	angleUnit : function(v1 : Vec3, v2 : Vec3) : number
	--- Get the angle between two vectors.
	-- @param v1 first vector
	-- @param v2 second vector
	-- @return angle in radians
	angle : function(v1 : Vec3, v2 : Vec3) : number
	--- Get the angle in the XY plane.
	-- @param v vector
	-- @return angle in radians
	xyAngle : function(v : Vec3) : number

	--- Convert vector to an array of three numbers.
	-- @param v vector
	-- @return array with x, y, z components
	toArray : function(v : Vec3) : Table3
	--- Create vector from an array of three numbers.
	-- @param t array with x, y, z components
	-- @return vector
	fromArray : function(t : Table3) : Vec3

	--- Convert vector to a string representation.
	-- @param v vector
	-- @return string representation
	print : function(v : Vec3) : string
end

recordDef = false
