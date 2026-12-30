recordDef = true

global record FreeCamOptions
	record FreeCamOptionsParam
		getGameContext : function() : GameContext
	end
	record FreeCamToolParam
		cockpitCameraForEntity : Engine.Entity
	end
	FreeCamOptions : Recipe<FreeCamOptionsParam>
	FreeCamTool : ReactToolDefinition<FreeCamToolParam>
end

recordDef = false
