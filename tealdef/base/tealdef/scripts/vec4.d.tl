recordDef = true

global record Vec4iSerialized
	record Vec4i
		x : integer
		y : integer
		z : integer
		w : integer
	end
end

global record Vec4Serialized
	record Table4 is {number} end -- of lenght 4

	record Vec4
		x : number
		y : number
		z : number
		w : number

		metamethod __add : function(v1 : Vec4, v2 : Vec4) : Vec4
		metamethod __sub : function(v1 : Vec4, v2 : Vec4) : Vec4
		metamethod __mul : function(f : number, v : Vec4) : Vec4
		metamethod __div : function(v : Vec4, d : number) : Vec4
	end

	new : function(x : number, y : number, z : number, w : number) : Vec4

	add : function(v1 : Vec4, v2 : Vec4) : Vec4
	sub : function(v1 : Vec4, v2 : Vec4) : Vec4
	mul : function(f : number, v : Vec4) : Vec4
	div : function(v : Vec4, d : number) : Vec4

	--- Convert vector to an array of four numbers.
	-- @param v vector
	-- @return array with x, y, z, w components
	toArray : function(v : Vec4) : Table4
	--- Create vector from an array of four numbers.
	-- @param t array with x, y, z, w components
	-- @return vector
	fromArray : function(t : Table4) : Vec4

	--- Convert vector to a string representation.
	-- @param v vector
	-- @return string representation
	print : function(v : Vec4) : string
end

recordDef = false
