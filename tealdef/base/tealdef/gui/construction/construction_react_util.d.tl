recordDef = true

global record StampData 
	heightmap : string
	icon : string
end

global record ConstructionReactUtil
	record ItemDisableCache
		company : CompanyUtil.ConstructionDisableCacheData
	end

	record ItemDisableReason
		reason : string
		elapsedCooldownFraction : number
		category : string
	end

	record ConstructionMenuSetTabEventParam
		tabIndex : integer
		allowStacking : boolean
		sublistId : string
	end

	record ConstructionMenuSelectConstructionEventParam
		resName : ResName
	end

	record SimpleTooltipRecipeParams
		record MessageGoodOrBad
			message : string
			good : boolean
			bad : boolean
		end
		message : MessageGoodOrBad
		cost : integer
	end
	
	record DefinitionWithFilterCategories
		definition : ConstructionDefinition
		filterCategories : {string}
	end

	getConstructionDefinitions : function() : {ConstructionDefinition}
	convertScriptParamsToMenuParams : function(descParams : {ScriptParam}, filterByPostconstructionModifiable? : boolean) : {ConstructionMenuParam}
	getPerksProspectionDefinitions : function() : {ConstructionDefinition}
	getModuleDefinitions : function() : {ConstructionDefinition}
	getStreetDefinitions : function(tramOnly? : boolean) : {ConstructionDefinition}
	getStreetToolsHudIcons : function(depotType : ConstructionActionHudIconConstructionType) : ConstructionActionHudIcons
	getTrackDefinitions : function() : {ConstructionDefinition}
	getMaterialsDefinitions : function(terrainToolData : ConstructionToolParam.TerrainToolData, includeEraser : boolean) : {ConstructionDefinition}

	-- Note: no ordering guarantees. The same item might appear more than once (if actually present in multiple tabs).
	-- SLOW!
	forEachDefinition : function(fn : function(definition : ConstructionDefinition), repository : ConstructionActionRepository)

	makeItemDisabledCache : function(allDefinitions : {ConstructionDefinition}) : ItemDisableCache
	checkItemDisabledDefault : function(ConstructionDefinition, cache : ItemDisableCache) : ItemDisableReason
	checkItemRemainingNum : function(definition : ConstructionDefinition, cache : ItemDisableCache) : integer | nil

	makeUndergroundParam : function(stepValueFn : (function(value : integer, direction : integer, precise : boolean) : integer),
		checkEnabledFn? : (function(params : {string : number}) : ConstructionMenuParam.CheckEnabledResult), defaultUnderground? : boolean) : ConstructionMenuParam

	record BrushConstructionArgs
		numSizes : integer
		minSize : number
		maxSize : number
		scale : number
		prefix : string
		defaultStrength : number
		single : boolean
		slope : boolean
		invert : boolean
		invertTooltip : string
		randomize : boolean
		ignoreCollision : boolean
		eraseWhenEmpty : boolean
		heightMaps : {integer}
	end

	getBrushConstructionParams : function(args : ConstructionReactUtil.BrushConstructionArgs) : {ConstructionMenuParam}

	getMenuCategories : function(repository : ConstructionActionRepository) : {ConstructionMenu : {{ConstructionMenuCategory, {ConstructionDefinition}}}}

	getConstructionActionRepository : function(terrainToolData : ConstructionToolParam.TerrainToolData, hasHeightMapTextureTool : boolean) : ConstructionActionRepository
	getActionParams : function(definition : ConstructionDefinition, params : {string : number}, repository : ConstructionActionRepository,
		isGamepadMode : boolean, refParams : ReactRefWrapApiT<any, ConstructionMenuParamsAPI>, entity : Engine.Entity, accessNotificationCacheFn : (function(Engine.Entity) : {Notification}),
		sublistParamsApi : ReactRefWrapApiT<any, ConstructionMenuParamsAPI>, disableLayersIA : boolean
	) : ConstructionMenuActionParams

	-- Very slow -> Do not use! If needed, get allCompanyDefinitionsCacheRef from game.tl
	getAllCompanyDefinitions : function(terrainToolData : ConstructionToolParam.TerrainToolData) : {ConstructionDefinition}

	constructIcon : function(icon : IconWithAvailability, locked : boolean) : TreeNodeId

	mergeLayerConfig : function(fromConstructionItem : LayerConfig, preferredLayerConfig : LayerConfig) : LayerConfig
	makeWhiteScreen : function(layerConfig : LayerConfig, layerColors : LayerColors)

	SimpleTooltipRecipe : Recipe<ConstructionReactUtil.SimpleTooltipRecipeParams>
	RegisterCustomSelectorBasedActionRecipe : function<P>(recipeName : string, outerParams : RegisterCustomSelectorBasedActionRecipeParams<P>) : Recipe<ConstructionCustomActionParams<P>>
end


recordDef = false
