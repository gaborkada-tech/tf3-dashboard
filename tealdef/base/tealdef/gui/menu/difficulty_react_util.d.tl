recordDef = true

global record DifficultyReactUtil
	record DifficultyPresetTogglesParam
		modParams : {string:integer}
		setModParams : function({string:integer})
		onHover : function(boolean)
	end
	DifficultyPresetToggles : Recipe<DifficultyPresetTogglesParam>
end

recordDef = false
