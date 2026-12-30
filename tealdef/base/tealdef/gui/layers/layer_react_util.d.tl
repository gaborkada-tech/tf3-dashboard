recordDef = true

global record LayerReactUtil
	record GradientColorsOf2
		colorA : Vec4f
		colorB : Vec4f
		numberOfLevels : integer
		labelLeft : string
		labelRight : string
		iterativeLabels : boolean
	end

	record GradientColorsOf3
		colorA : Vec4f
		colorB : Vec4f
		colorC : Vec4f
		numberOfLevels : integer
		labelLeft : string
		labelRight : string
		iterativeLabels : boolean
	end

	record GradientColorsOfN
		colors : {Vec4f}
		numberOfLevels : integer
		labels : {string}
	end

	record GradientColor
		color : Vec4f
		label : string
	end

	makeGradientColorsOf2 : function(GradientColorsOf2) : {GradientColor}
	makeGradientColorsOfN : function(GradientColorsOfN) : {GradientColor}
	buildMouseEmissionInfo : function(Engine.Component.EmissionGrid.Type) : TreeNodeId
	TownRatingHudIcon : Recipe2<string, Engine.Entity>
	TownDemandsHudIcon : Recipe<Engine.Entity>

	makeFilteredSelectorTooltips : function(selectedEntityRef : ReactRefT<Engine.Entity>, preFilter : {Engine.ComponentType}) : TreeNodeId

	record LayerLegendWrapperParam
		content : TreeNodeId
	end
	LayerLegendWrapper : Recipe<LayerLegendWrapperParam>

	record LayerLegendFakeWindowParam
		title : string
		legendRecipe : Recipe0
	end
	LayerLegendFakeWindow : Recipe<LayerLegendFakeWindowParam>

	createDefaultFallbackColor : function(surface : GResColor, details : GResColor, overwriteMapSurface? : boolean, overwriteMapDetails? : boolean) : LayerConfig.ColorPassFn.FallbackColor

	ColorIndicator : Recipe<string>
end

recordDef = false
