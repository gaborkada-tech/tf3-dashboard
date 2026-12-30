recordDef = true

global enum ConstructionMenu
	"ROAD"
	"RAIL"
	"WATER"
	"AIR"
	"ROADS"
	"TRACKS"
	"WAREHOUSE"
	"PERKS"
	"LANDSCAPING"
	"TOWN"
	"INDUSTRY"
	"BULLDOZER"
	"MODULES"
	"MODULE_BULLDOZER"
end

global record ConstructionMenuCategory
	category : string
	menu : ConstructionMenu
	name : string
	icon : ResName
	order : integer
end

global record ConstructionAvailability
	yearFrom : integer
	yearTo : integer
end

global record ConstructionMenuParamsAPI
	setActiveDefinition : function(definition : ConstructionDefinition, category : integer, categoryId : string) : {string : number}
	getParamsForDefinition : function(definition : ConstructionDefinition, category : integer) : {string : number}
	getStoredValues : function(category : integer) : {string : number}
	changeParam : function(index : integer, value : number)
	setParamDisabled : function(index : integer, disabled : boolean)
	isParamActive : function(key : string) : boolean
	getParam : function(index : integer) : ConstructionMenuParam
	getCategory : function() : integer
	getParamByKey : function(key : string) : ConstructionMenuParamInfo
	updateVisibility : function()
	getCurrentParams : function() : {string : number}
	onInfoPopupVisibilityChange : function(visible : boolean)
end

global record ConstructionMenuParam
	new : function() : ConstructionMenuParam

	key : string
	name : string
	tooltip : string
	values : {string}
	numbers : {number}
	defaultIndex : Index

	uiType : ScriptParamType
	iconStyle : ScriptParamUtil.ParamForUi.IconStyle
	location : ScriptParamLocation
	displayMode : ScriptParamDisplayMode

	yearFrom : integer
	yearTo : integer

	group : string
	tooltips : {string}

	enum CheckEnabledResult
		"Enabled"
		"Hidden"
		"Disabled"
		"InputActionOnly"
	end
	
	onChangeFn : function(newValue : number, paramsApi : ConstructionMenuParamsAPI, oldValue? : number)
	checkEnabledFn : function(params : {string : number}) : ConstructionMenuParam.CheckEnabledResult
	makeCompactButtonFn : function(value : number) : TreeNodeId
	formatValueFn : function (value : number) : string
	getImageFn : function(value : integer) : string
	stepValueFn : function(value : number, direction : integer, precise : boolean) : number

	getFilterObjectsFn : function() : {MenuCategoryUtil.FilterObject}, integer

	hideLabel : boolean

	resetOnCategoryChange : boolean
	resetOnMenuClose : boolean
	resetOnDefinitionChange : boolean
	preserveValueInAllCategories : boolean

	constructionParam : boolean

	id : string
end

global record ConstructionMenuParamInfo
	index : integer
	param : ConstructionMenuParam
	value : number
end

global enum ConstructionMenuAction
	"ACTION_CONSTRUCTION_BUILDER"
	"ACTION_STREET_BUILDER_UPGRADER"
	"ACTION_STREET_TERMINAL_BUILDER"
	"ACTION_BUS_LANE_TOOL"
	"ACTION_TRAM_TRACK_TOOL"
	"ACTION_PLAYER_OWNED_TOOL"
	"ACTION_TRAFFIC_LIGHT_TOOL"
	"ACTION_LANE_MODIFIER_TOOL"
	"ACTION_CROSSWALK_MODIFIER_TOOL"
	"ACTION_TRACK_BUILDER_UPGRADER"
	"ACTION_TRACK_ELECTRIFICATION_TOOL"
	"ACTION_TRACK_EDGE_DECORATION_TOOL"
	"ACTION_TERRAIN_MODIFIER_SMOOTH_TOOL"
	"ACTION_TERRAIN_MODIFIER_FLATTEN_TOOL"
	"ACTION_TERRAIN_MODIFIER_RAISE_TOOL"
	"ACTION_TERRAIN_MODIFIER_LOWER_TOOL"
	"ACTION_TERRAIN_MODIFIER_HEIGHTMAP_TOOL"
	"ACTION_TERRAIN_PAINTER"
	"ACTION_ASSET_BRUSH"
	"ACTION_TOWN_BUILDER"
	"ACTION_TOWN_BUILDER_EXPERIMENTAL"
	"ACTION_BULLDOZER"
	"ACTION_MODULE_BUILDER"
	"ACTION_MODULE_BULLDOZER"
	"ACTION_MARKETING"
	"ACTION_ECO_INDUSTRY"
	"ACTION_PROSPECTION"
	"ACTION_CUSTOM"
end

global enum ConstructionActionCustomHudIcons
	"MAINTENANCE_STATION"
end

global enum ConstructionActionHudIconStationType
	"CARGO"
	"PASSENGER"
end

global enum ConstructionActionHudIconConstructionType
	"ROAD" -- also includes TRAM
	"TRAM"
	"RAIL"
	"WATER"
end

global record ConstructionActionHudIconParams
	defaultIcons : {Engine.ComponentType}
	customIcons : {ConstructionActionCustomHudIcons}
	stationType : ConstructionActionHudIconStationType
	constructionType : ConstructionActionHudIconConstructionType
	depotType : ConstructionActionHudIconConstructionType
	accessNotificationCacheFn : function(entity:Engine.Entity) : {Notification}
	showPerksAndTowns : boolean
end

global record ConstructionActionHudIcons
	componentTypes : {Engine.ComponentType}
	showDistricts : boolean -- default nil/false -- note: true is only working, when componentTypes contains TOWN!!
	showTownBorders : boolean -- default nil/false -- note: true is only working, when componentTypes contains TOWN!!
	showPerksAndTowns : boolean -- default nil/false -- note: true is only working, when componentTypes contains TOWN!!
	params : ConstructionActionHudIconParams
end

global record ConstructionCustomActionParams<P>
	gameCtx : GameContext
	definition : ConstructionDefinition
	customParam : P
	isActive : boolean
	abort : function()
	setActionFn : function(fn : (function() : TreeNodeId), key2? : string)
	getCurrentParams : function() : {string : number}
end

global record ConstructionCustomAction<P>
	recipe : Recipe<ConstructionCustomActionParams<P>>
	customParam : P
end

global record SelectorBasedActionHoverResult
	param : Builtin.ActionTooltipParam<any>
	mouseCursor : integer
end

global record RegisterCustomSelectorBasedActionRecipeParams<P>
	isAvailable : function(params : ConstructionCustomActionParams<P>) : boolean
	isActive : boolean
	onHover : function(ConstructionCustomActionParams<P>, entity : Engine.Entity, indices : {integer}, details : Gui.SelectionDetails) : SelectorBasedActionHoverResult
	onSelect : function(ConstructionCustomActionParams<P>, entity : Engine.Entity)
	filter : function(entity : Engine.Entity)
end

global record IconWithAvailability
	icon : string
	lockedIcon : string
	yearFrom : {{ integer, string }}
end

global record ConstructionDefinition
	record DefinitionDisabled
		message : string
	end
	action : ConstructionMenuAction
	resName : ResName
	constructions : {ResName}
	builderAudioRes : {ResName}
	resIndex : integer -- for terrainPainter
	icon : IconWithAvailability
	previewIcon : IconWithAvailability
	name : string
	description : string
	params : {ConstructionMenuParam}
	categories : {string}
	availability : ConstructionAvailability
	placementTag : string
	metadata : ConstructionDescMetadata
	constructionTemplate : integer
	hudIcons : ConstructionActionHudIcons
	showInAllCategories : boolean
	disabled : DefinitionDisabled

	terrainContours : boolean
	navigableWater : boolean

	configureLayerScript : ScriptRef
	configureHudIconsScript : ScriptRef

	customAction : ConstructionCustomAction<any>
	order : integer
	attributes : { string :  { number, number } }
	attributesCostPerKm : boolean
	costsYearProgression : boolean
	cargoTypeSet : CargoTypeSet
	keepDisabledActive : boolean
	showNumRemaining : boolean
	numRemaining : integer
	menuCategory : ModelMetadata.MenuCategory
	moduleType : string
	categoryList : ModelMetadata.CategoryList
end

global record ConstructionMenuActionParams
	constructionActionParams : Builtin.ConstructionActionParam
	hudIconManagerParams : Builtin.HudIconManagerConfigParam<ConstructionActionHudIconParams>
	layerConfig : LayerConfig
end

global record ConstructionMenuModuleCategory
	categoryName : string
	category : string
	icon : string
	modules : {{string, ModuleDesc}}
	typeAvailability : {string : ConstructionAvailability}
end

global record ConstructionActionRepository
	terrainModifierHeightmaps : {integer}
	cargoTypes : {CargoTypeId}
	landUse2CargoTypes : {LandUseType : {CargoTypeId}}
	terrainToolData : ConstructionToolParam.TerrainToolData
	hasHeightMapTextureTool : boolean
end

global record ConstructionToolData
	getDefinitionFn : ScriptRef
	isDisabledFn : ScriptRef
end

recordDef = false
