recordDef = true

global record ParamUtil
	record ScriptRef
		--- Path to the script file
		fileName : string
		--- Parameters passed to the script
		params : table
	end

	--- Create default rail track type parameters.
	-- @return script param for default rail track type selection
	makeTrackTypeDefaultParam : function() : ScriptParam
	--- Create high-speed rail track type parameters.
	-- @return script param for high-speed rail track type selection
	makeTrackTypeHighSpeedParam : function() : ScriptParam
	--- Create rail catenary parameters.
	-- @return script param for rail catenary toggle
	makeTrackCatenaryParam : function() : ScriptParam

	--- Create default tram track type parameters.
	-- @return script param for default tram track type selection
	makeTramTrackDefaultParam : function() : ScriptParam
	--- Create electric tram track type parameters.
	-- @return script param for electric tram track type selection
	makeTramTrackElectricParam : function() : ScriptParam
	--- Create tram catenary parameters.
	-- @return script param for tram catenary toggle
	makeTramCatenaryParam : function() : ScriptParam

	--- Get available rail track type values.
	-- @param withCaternay whether to include catenary variants
	-- @return list of track type template paths
	getRailTrackTypes : function(withCaternay : boolean) : {string}

	--- Create rotation parameters.
	-- @param key unique parameter key
	-- @param name display name
	-- @return script param for rotation selection
	makeRotationParam : function(key : string, name : string) : ScriptParam

	-- Year from which catenaries are available for tram tracks
	tramCatenaryYearFrom : integer
end

recordDef = false
