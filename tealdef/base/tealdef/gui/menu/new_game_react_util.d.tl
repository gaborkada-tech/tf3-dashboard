recordDef = true

global record NewGameReactUtil
	makeDefaultBaseModParams : function() : {string : Index}
	makeDefaultConfigDictForClimate : function(climate : string) : {{string, string}}

	record Generator
		name : string
		order : integer
	end

	record MapConfig
		possibleGenerators : {Generator}
		climateDesc : ClimateDesc
	end
	gatherMapConfig : function(configDict : {{string, string}}) : MapConfig

	autoActivateConfigDictMods : function(activeMods : {string}, initialConfigDict : {{string, string}}) : {string}

	record StatesBundle
		mapParamsState : NewGameReactUtil.NewGameState
		mapGenParamsState : {string : integer}
		activeModsState : {string}
		activeModsParamsState : {string : {string : integer}}
	end
	prepareState : function(initialConfigDict :  {{string, string}}, possibleGenerators : {NewGameReactUtil.Generator}, initial : integer, autoActivateMods : boolean) : StatesBundle

	record NewGameState
		startYearIndex : integer
		terrainGenerator : string
		seed : string
	end

	record SettingsEntry
		title : string
		description : string
		hintIdKey : string
		element : TreeNodeId
	end

	searchBuildAndAddScriptParamComp : function(settings : {NewGameReactUtil.SettingsEntry},
												activeModsParamsState : ReactStateT<{string : {string : integer}}>,
												key : string,
												addSpacer? : boolean,
												filterTags? : {string},
												otherKeysToSet? : {string}) : TreeNodeId

	addNamesSettingsEntry : function(settings : {NewGameReactUtil.SettingsEntry}, configDictState : ReactStateT<{{string, string}}>)

	addStartYearSettingsEntry : function(settings : {NewGameReactUtil.SettingsEntry}, mapState : ReactStateT<GameMap>, mapParamsState : ReactStateT<NewGameReactUtil.NewGameState>)
	addTutorialSettingsEntry : function(settings : {NewGameReactUtil.SettingsEntry}, activeModsParamsState : ReactStateT<{string : {string : integer}}>, filterTags : {string})

	addSeedSettingsEntry : function(settings : {NewGameReactUtil.SettingsEntry}, mapState : ReactStateT<GameMap>, mapParamsState : ReactStateT<NewGameReactUtil.NewGameState>)
	addMapSizeSettingsEntry : function(settings : {NewGameReactUtil.SettingsEntry}, activeModsParamsState : ReactStateT<{string : {string : integer}}>, filterTags? : {string})
	addMapFormatSettingsEntry : function(settings : {NewGameReactUtil.SettingsEntry}, activeModsParamsState : ReactStateT<{string : {string : integer}}>, filterTags? : {string})

	addInitialWeatherSettingsEntry : function(settings : {NewGameReactUtil.SettingsEntry}, activeModsParamsState : ReactStateT<{string : {string : integer}}>, filterTags? : {string})
	addInitialTimeOfDaySettingsEntry : function(settings : {NewGameReactUtil.SettingsEntry}, activeModsParamsState : ReactStateT<{string : {string : integer}}>, filterTags? : {string})

	addGeneratorSettingsEntry : function(settings : {NewGameReactUtil.SettingsEntry},
										possibleGenerators : {NewGameReactUtil.Generator},
										mapState : ReactStateT<GameMap>,
										mapParamsState : ReactStateT<NewGameReactUtil.NewGameState>)

	addTerrainParameterSettingsEntry : function(settings : {NewGameReactUtil.SettingsEntry},
												mapState : ReactStateT<GameMap>,
												mapParamsState : ReactStateT<NewGameReactUtil.NewGameState>,
												mapGenParamsState : ReactStateT<{string : integer}>)

	getYearValues : function() : {integer}
	getYearScriptParam : function() : ScriptParam

	getInitialTimeOfDayValues : function() : {integer}
	getInitialCloudCoverageValues: function() : {number}

	calculateSeedString : function(maxLen : integer) : string

	getFilterTags : function() : {string}
	getPlatformFilterTags : function() : {string}

	findConfigDictIndex : function<K, V>(dict : {{K, V}}, key : K) : integer
end

recordDef = false
