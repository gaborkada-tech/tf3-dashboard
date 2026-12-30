recordDef = true

global record LayerCargoFlow
	getConfig : function(includePassengers : boolean) : LayerConfig
	Legend : Recipe0
	Layer : Recipe<LayersButtonRidge.LayerContentParam>
	getHudIconPreFilter : function() : {Engine.ComponentType}
	HudIconMaster : Recipe2<Builtin.HudIconParam, LayersButtonRidge.HudIconUserParam>

	record HudIconUserParam is LayersButtonRidge.HudIconUserParam
		includePassengers : boolean
		districtsDemandsShowPercentage : boolean
	end
end

recordDef = false
