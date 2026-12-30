recordDef = true

global record Vec2iSerialized
	record Vec2i
		x : integer
		y : integer
	end
end

global record Vec2Serialized
	record Table2 is {number} end -- of lenght 2

	record Vec2
		x : number
		y : number

		metamethod __add : function(v1 : Vec2, v2 : Vec2) : Vec2
		metamethod __sub : function(v1 : Vec2, v2 : Vec2) : Vec2
		metamethod __mul : function(f : number, v : Vec2) : Vec2
		metamethod __div : function (v : Vec2, d : number) : Vec2
	end

	new : function(x : number, y : number) : Vec2

	add : function(v1 : Vec2, v2 : Vec2) : Vec2
	sub : function(v1 : Vec2, v2 : Vec2) : Vec2
	mul : function(f : number, v : Vec2) : Vec2
	div : function(v : Vec2, f : number) : Vec2
	componentwiseMul : function(v1 : Vec2, v2 : Vec2) : Vec2
	componentwiseDiv : function(v1 : Vec2, v2 : Vec2) : Vec2

	--- Get the length (magnitude) of the vector.
	-- @param v vector
	-- @return length of the vector
	length : function(v : Vec2) : number
	--- Get the distance between two vectors.
	-- @param v1 first vector
	-- @param v2 second vector
	-- @return distance between the vectors
	distance : function(v1 : Vec2, v2 : Vec2) : number
	--- Compute the dot product of two vectors.
	-- @param v1 first vector
	-- @param v2 second vector
	-- @return dot product
	dot : function(v1 : Vec2, v2 : Vec2) : number
	--- Get the angle between two vectors.
	-- @param v1 first vector
	-- @param v2 second vector
	-- @return angle in radians
	angle : function(v1 : Vec2, v2 : Vec2) : number

	--- Normalize the vector (make it unit length).
	-- @param v vector to normalize
	-- @return normalized vector
	normalize : function(v : Vec2) : Vec2
	--- Rotate the vector by 90 degrees.
	-- @param v vector to rotate
	-- @return rotated vector
	rotate90 : function(v : Vec2)  : Vec2
	--- Linear interpolation between two vectors.
	-- @param v1 first vector
	-- @param v2 second vector
	-- @param s interpolation factor [0, 1]
	-- @return interpolated vector
	lerp : function(v1 : Vec2, v2 : Vec2, s : number) : Vec2
	--- Hermite interpolation between two points with tangents.
	-- @param p0 start point
	-- @param p1 end point
	-- @param t0 start tangent
	-- @param t1 end tangent
	-- @param s interpolation factor [0, 1]
	-- @return interpolated vector
	herp : function(p0 : Vec2, p1 : Vec2, t0 : Vec2, t1 : Vec2, s : number) : Vec2
	--- Derivative of Hermite interpolation.
	-- @param p0 start point
	-- @param p1 end point
	-- @param t0 start tangent
	-- @param t1 end tangent
	-- @param s interpolation factor [0, 1]
	-- @return derivative vector
	herpPrime : function(p0 : Vec2, p1 : Vec2, t0 : Vec2, t1 : Vec2, s : number) : Vec2
	--- Create a unit vector from an angle.
	-- @param a angle in radians
	-- @return unit vector
	fromAngle : function(a : number) : Vec2

	--- Convert vector to an array of two numbers.
	-- @param v vector
	-- @return array with x and y components
	toArray : function(v : Vec2) : Table2
	--- Create vector from an array of two numbers.
	-- @param t array with x and y components
	-- @return vector
	fromArray : function(t : Table2) : Vec2

	--- Convert vector to a string representation.
	-- @param v vector
	-- @return string representation
	print : function(v : Vec2) : string
end

recordDef = false
