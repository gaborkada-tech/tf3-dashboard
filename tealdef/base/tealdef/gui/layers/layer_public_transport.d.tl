recordDef = true

global record LayerPublicTransport
	getConfig : function() : LayerConfig
	Legend : Recipe0
	Layer : Recipe<LayersButtonRidge.LayerContentParam>
	getHudIconPreFilter : function() : {Engine.ComponentType}
	HudIconMaster : Recipe2<Builtin.HudIconParam, LayersButtonRidge.HudIconUserParam>
end

recordDef = false
