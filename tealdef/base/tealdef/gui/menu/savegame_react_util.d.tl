recordDef = true

global record SavegameReactUtil
	record SavegameCardParams
		saveGame : SaveGroup
		saveGameNamespace : string
		mapEditor : boolean
		mapNewGame : boolean
		builtinSavegame : boolean
		modMap : boolean
		deluxeMap : boolean
		onClickMain : function(SaveGameData, SaveGameId) -- optional
		onClickDetails : function(SaveGameData, SaveGameId) -- optional
		onDoubleClickMain : function(SaveGameData, SaveGameId) -- optional
		save : boolean
		extraClass : string
		calloutContainerRef : ReactRefWrapApi0<CalloutApi>
		commonParams : CommonMenuParams
	end

	record SavegameFiltersParam
		enum SortMode
			"Name"
			"Date"
		end
		sortMode : SortMode
		setSortMode : function(mode : SortMode)
		filterText : string
		setFilterText : function(text : string)
	end

	record SelectedSavegame
		saveGroup : GroupId
		savegameData : SaveGameData
		initialData : SaveGameData
		index : integer
	end

	record SavegameCardSelectParams
		selectedSavegame : SelectedSavegame
		saveNameSpace : string
		map : boolean
		inPauseMenu : boolean
		commonParams : CommonMenuParams
		onDelete : function()
	end

	makeModIdList : function({string}) : {Mod.ModId}
	makeModStringList : function({Mod.ModId}) : {string}
	groupSaves : function(savegames : {SaveGameInfo}, filter : string, prefix : string, sortMode? : SavegameFiltersParam.SortMode, ascending? : boolean, saveTypeFilter? : SaveGameType) : {SaveGroup}
	getSaveGroupAndType : function(saveName : string) : string, SaveGameType, string, string -- group, type, ingame date, file timestamp

	enum ErrorType
		"ModMissing"
		"CannotLoad"
		"UnsupportedMapDimension"
	end
	checkForError : function(savegameData : SaveGameData) : {ErrorType}, string

	SavegameCard : Recipe<SavegameCardParams>
	SavegameFilters : Recipe<SavegameFiltersParam>
	SavegameSelectCard : Recipe<SavegameCardSelectParams>
	SavegameStorageBar : Recipe0

	record LoadPreviewParam
		saveGameData : SaveGameData
		saveGameId : SaveGameId
	end
	LoadPreview : Recipe<LoadPreviewParam>

	record ScrollableAchievementsListParams
		enableRightStickNavigation : boolean
	end
	ScrollableAchievementsList : Recipe<ScrollableAchievementsListParams>

	record CampaignInfo
		record MissionInfo
			name : string
			desc : MissionDesc
			enabled : boolean
		end
		missionInfo : {MissionInfo}
		desc : CampaignDesc
		highestUnlocked : integer
	end
	getCampaignInfoSorted : function(campaign : ResName) : CampaignInfo
end

recordDef = false
