recordDef = true

global record UILoansWindowParam
	onClose : function()
end

global record UIMarketingWindowParam
	onClose : function()
	townEntityId : Engine.Entity
end

global record ContextHelperWindowParam
	onClose : function()
	gameCtx : GameContext
	startWithWelcome : boolean
end

global record ConstructionToolParam is ToolReactUtil.IToolParam
	record TerrainToolData
		minSize : number
		maxSize : number
		scale : number
	end
	terrainToolData : TerrainToolData

	hasHeightMapGenerator : boolean
	hasHeightMapImporter : boolean
	hasHeightMapExporter : boolean
	hasHeightMapTextureTool : boolean
	hasTownGenerator : boolean
	hasIndustryGenerator : boolean

	bulldozerHudIconFilter : {Engine.ComponentType}

	onBack : function()
	tabKey : string

	onPop : function()
	popDueToPushRef : ReactRefT<boolean>
end
global record ConstructionToolWindowParam is ToolReactUtil.IToolWindowParam<ConstructionToolParam> end

recordDef = false
