recordDef = true

global record LayerCargo
	getConfig : function(cargoIndex : CargoTypeId) : LayerConfig
	Legend : Recipe0
	Layer : Recipe<LayersButtonRidge.LayerContentParam>

	record HudIconUserParam is LayersButtonRidge.HudIconUserParam
		getSelectedCargoTypeId : function() : CargoTypeId
	end
	HudIconMaster : Recipe2<Builtin.HudIconParam, HudIconUserParam>
	getHudIconPreFilter : function() : {Engine.ComponentType}
end

recordDef = false
