recordDef = true

global record GameTooltips
	interface DefaultEntityTooltipParam
		entityRef : ReactRefT<Engine.Entity>
		filter : function(entity : Engine.Entity) : boolean
	end
	DefaultEntityToolTip : Recipe<DefaultEntityTooltipParam>
	
	enum TerrainTooltipMode
		"Height"
		"Noise"
		"Pollution"
	end
	record TerrainTooltipParam is DefaultEntityTooltipParam
		mode : TerrainTooltipMode
	end
	TerrainTooltip : Recipe<TerrainTooltipParam>
end

recordDef = false
