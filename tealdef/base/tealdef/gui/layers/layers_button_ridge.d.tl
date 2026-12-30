recordDef = true

global record LayersButtonRidge
	enum LayersMode
		"StandaloneTool"
		"ConstructionMenuAssist"
	end
	record LayerButtonsParam
		enum ButtonKey
			"Terrain"
			"Civilization"
			"Infrastructure"
			"Traffic"
			"Satisfaction"
			"DeliveryOnTime"
			"PassengerFlow"
			"CargoFlow"
			"Noise"
			"Pollution"
			"HUDFilter"
		end
		layersEnabled : {ButtonKey : boolean}
		gameCtx : GameContext
	end
	ExpandableLayerButton : Recipe<LayerButtonsParam>

	record LayerContentParam is ToolReactUtil.ToolWindowParamPayload<LayerToolParam>
		meta : Meta
	end

	record LayerToolParam is ToolReactUtil.IToolParam
		record Data
			title : string
			class : string
			content : Recipe<LayerContentParam>
			gameCtx : GameContext
		end

		data : Data
		onBack : function()
		switchToPrevious : function()
		switchToNext : function()
		reduce : function()
		onMount : function(ReactRefWrap)
	end

	interface HudIconUserParam is HudIconToolbox.HudIconMasterUserParam end

	record OpenLayerRidgeEventParams
		layer : string
		stack : boolean
	end

	record PreferredLayerConfigEvent
		config : LayerConfig
	end
end

recordDef = false
