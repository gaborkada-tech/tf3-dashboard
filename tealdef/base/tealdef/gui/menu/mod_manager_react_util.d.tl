recordDef = true

global record ModManagerReactUtil
	makeErrorMessage : function(err : Modhub.ModHubErrorCode) : string
	
	showMessageBox : function(wc : Builtin.WindowAPI, setBlockedForModal : function(boolean), title : string, message : string)

	createAsyncRef  : function() : ReactRefT<Modhub.UniquePendingRequestId>
	setAsyncRef  : function(ref : ReactRefT<Modhub.UniquePendingRequestId>, request : Modhub.UniquePendingRequestId)

	enum ModAction
		"ForceUninstall"
		"Report"
	end	
	
	enum GalleryState
		"Loading"
		"MissingLogo"
		"InvalidImage"
		"Ready"
	end

	record ModInfoIcon
		iconPath : string
		title : string
		tooltip : string
		critical : boolean
	end

	record DialogButton
		text : string
		isSecondary : boolean
		onClick : function()
	end

	record MissingDependenciesParams
		title : string
		message : string
		names : {string}
		dependenciesMessage : string
		dependencies : {ModDependency}
		footer : string
		buttons : {DialogButton}
	end

	record ModDependency
		modId : Modhub.ModId
		name : string
	end

	record ModManagerContext
		backendId : Modhub.BackendId
		wc : ReactRefWrapApiT<Builtin.WindowContainerDelegateParam, Builtin.WindowAPI>
		setBlockedForModal : function(blocked : boolean)
		calloutContainerRef : ReactRefWrapApi0<CalloutApi>

		onRefresh : function()

		createModTile : function (
			displayData : Modhub.ModBrowserDisplayData,
			index : integer,
			isCurated : boolean
		) : TreeNodeId
	end

	showErrorBox : function(windowApi : Builtin.WindowAPI, setBlockedForModal : function(boolean), title : string, errorCode? : Modhub.ModHubErrorCode)
	showLoginDialog : function(context : ModManagerContext, onLogin? : function())
	showReportDialog : function(context : ModManagerContext, modId : Modhub.ModId)
	showUninstallDialog : function(context : ModManagerContext, modId : Modhub.ModId, modTitle : string)
	checkMissingDependencies : function(context : ModManagerContext, modIds : {Modhub.ModId}, asyncRef : ReactRefT<Modhub.UniquePendingRequestId>)
	fetchMissingDependencies : function(modIds : {Modhub.ModId}, asyncRef : ReactRefT<Modhub.UniquePendingRequestId>, onDone : function({ModDependency}))
	showMissingDependenciesDialog : function(context : ModManagerContext, params : MissingDependenciesParams)
	showShareSavegameDialog : function(context : ModManagerContext, saveId : SaveGameId, savegame : boolean)
	showValidationReportDialog : function(context : ModManagerContext, result : Modhub.ModValidatorResult)
	doRequiredUserAction : function(context : ModManagerContext, action : function())
	
	getTotalModMemoryMB : function(modIds : {Mod.ModId}) : integer
	
	record ModImageParams
		context : ModManagerContext
		request : Modhub.GetModMediaRequest
		result : Modhub.AsyncResult<Modhub.ModMediaData>
		imagePath : string
		modMediaType : Modhub.ModMediaType
		revision : integer -- changing it reloads the image even if the request is the same (e.g. file changed on disk)
	end
	ModImage : Recipe<ModImageParams>

	record ModImageApi 
		hasData : function() : boolean
		getError : function() : Modhub.ModHubErrorCode
	end

	record ModTileParams
		context : ModManagerContext
		modPublishHelper : ReactRefT<Modhub.ModPublishHelper>
		modHubId : Modhub.ModId
		modInfo : Modhub.ModInfo
		modId : Mod.ModId
		sortType : Modhub.SortType
		onClick : function
		leftInfoIcons : {ModInfoIcon}
		customSortInfoIcon : ModInfoIcon
		createButtons : function() : {TreeNodeId}
		onRefresh : function()
		imageRevision : integer -- see ModImageParams.revision
	end
	ModTile : Recipe<ModTileParams>

	record ModTilesNotAvailableParams
		layout : TreeNodeId
	end
	ModTilesNotAvailable : Recipe<ModTilesNotAvailableParams>

	DisplayRows : integer
	DisplayCols : integer
	DisplayPerPage : integer
	
	record ModListPagerParams
		currentPage : integer
		numPages : integer
		totalResults : integer

		onPageClick : function(pageNum : integer)
		onNextClick : function()
		onPrevClick : function()
	end
	ModListPager : Recipe<ModListPagerParams>

	record ModManagementStatusParams
		context : ModManagerContext
		upload : boolean
	end
	ModManagementStatus : Recipe<ModManagementStatusParams>
	
	record ModListStatusParams
		currentPage : integer
		displayPerPage : integer
		totalPages : integer
		totalResults : integer
	end
	ModListStatus : Recipe<ModListStatusParams>
	
	record SortComboboxParams
		sortOrders : {Modhub.SortOrder}
		sortType : Modhub.SortType
		onSortChange : function(Modhub.SortType)
	end
	SortCombobox : Recipe<SortComboboxParams>
	
	record ModSubscribeButtonParams
		context : ModManagerContext
		modId : Modhub.ModId
		modExists : boolean
		checkDependencies : boolean
	end
	ModSubscribeButton : Recipe<ModSubscribeButtonParams>

	record ModActivateButtonParams
		active : boolean
		missing : boolean
		onValueChange : function(value : boolean)
	end
	ModActivateButton : Recipe<ModActivateButtonParams>

	record ModVoteButtonBarParams
		context : ModManagerContext
		modInfo : Modhub.ModInfo
	end
	ModVoteButtonBar : Recipe<ModVoteButtonBarParams>

	record ModSearchFieldParams
		value : string
		onChange : function(string)
	end
	ModSearchField : Recipe<ModSearchFieldParams>

	record ModFilterMenuParams
		sortAndFilterOptions : Modhub.SortAndFilterOptions
		getTagToggled : function(string) : boolean
		onToggleTag : function(string)
		topItems : {TreeNodeId}
		bottomItems : {TreeNodeId}
	end
	ModFilterMenu : Recipe<ModFilterMenuParams>

	record UserActionsParams
		context : ModManagerContext
		doRefresh : function()
		doLogIn : function()
	end
	UserActions : Recipe<UserActionsParams>
	
	record ModUploadFormParams
		context : ModManagerContext
		modPublishHelper : ReactRefT<Modhub.ModPublishHelper>
		modId : Modhub.ModId
		errorMessage : string
		loadingMessage : string
		onRefresh : function()
		publishSettings : Modhub.PublishSettings
		onClose : function()
		disableValidator : boolean
	end
	ModUploadForm : Recipe<ModUploadFormParams>

	ModUploadNotAvailable : Recipe<ModUploadFormParams>

	record ModDetailsParams
		context : ModManagerContext
		uploadContext : ModManagerContext
		modPublishHelper : ReactRefT<Modhub.ModPublishHelper>
		onRefresh : function()
		modId : Modhub.ModId
		title : string
		logoImage : string
		url : string
		description : string
		imageParams : {ModImageParams}
		hasResult : boolean
		isCurated : boolean
	end
	ModDetails : Recipe<ModDetailsParams>
	
	record ModAuthorParams
		context : ModManagerContext
		uploadContext : ModManagerContext
		modPublishHelper : ReactRefT<Modhub.ModPublishHelper>
		onRefresh : function()
		onClose : function()
		modId : Modhub.ModId
		authorName : string
		userPortal : Modhub.UserPortal
		onShowAuthorMods : function()
		isUserNameSearchEnabled : boolean
	end
	ModAuthor : Recipe<ModAuthorParams>

	record ModDependencyEntry
		name : string
		action : TreeNodeId
	end

	record ModDependenciesParams
		entries : {ModDependencyEntry}
	end
	ModDependencies : Recipe<ModDependenciesParams>
	
	record ModTagsParams
		context : ModManagerContext
		tags : {string}
		uploadContext : ModManagerContext
		modPublishHelper : ReactRefT<Modhub.ModPublishHelper>
		onRefresh : function()
		modId : Modhub.ModId
	end
	ModTags : Recipe<ModTagsParams>
	
	record ModStatsParams
		context : ModManagerContext
		modInfo : Modhub.ModInfo
	end
	ModStats : Recipe<ModStatsParams>
	
	record ImageGalleryParams
		context : ModManagerContext
		modPublishHelper : ReactRefT<Modhub.ModPublishHelper>
		modId : Modhub.ModId
		imageParams : {ModImageParams}
		showSelector : boolean
		onRefresh : function()
	end
	ImageGallery : Recipe<ImageGalleryParams>
	
	record ModGalleryApi 
		getState : function() : GalleryState
	end
	
	record ModDetailsApi 
		getGalleryState : function() : GalleryState
	end

	record ModBrowserTabParams
		context : ModManagerContext
		dataProvider : ReactRefT<Modhub.ModBrowserDataProvider>
		additionalTopBarItems : {TreeNodeId}
		additionalBottomBarItems : {TreeNodeId}
		aboveMainContentItem : TreeNodeId
		showComboBox : boolean
		hideSortComboBox : boolean
		createMainContent : function(displayData : Modhub.ModBrowserDisplayData) : TreeNodeId
	end
	ModBrowserTab : Recipe<ModBrowserTabParams>

	record ModManagerDetailsPageParams
		context : ModManagerContext
		uploadContext : ModManagerContext
		modId : Modhub.ModId
		modPublishHelperRef : ReactRefT<Modhub.ModPublishHelper>
		onClose : function()
		detailsBack : function(userSearchId? : Modhub.UserId, authorName? : string)
		isUserNameSearchEnabled : boolean
		isCurated : boolean
		inPauseMenu : boolean
	end

	record ModSelectorDetailsPageParams
		mod : string
		modInfo : Modhub.ModInfo
		modParams : {string : integer}
		isModActive : function(modName : string)
		toggleMod : function(modName : string)
		onParamChanged : function(key : string, index : integer)
		onClose : function()
		isCurated : boolean
		inPauseMenu : boolean
	end

	record ModDetailsWindowParams
		title : string
		modManagerParams : ModManagerDetailsPageParams
		modSelectorParams : ModSelectorDetailsPageParams	
		onClose : function()
	end
	ModDetailsWindow : Recipe<ModDetailsWindowParams>

	record SourceInfo
		iconPath : string
		title : string
	end

	getSourceInfo : function(source : string) : SourceInfo

	record SortTypeInfo
		title : string
	end
	getSortTypeInfo : function(sortType : Modhub.SortType) : SortTypeInfo

	record TagInfo
		name : string
	end
	getTagInfo : function(tag : string) : TagInfo

	record StorageBarParams
		backendId : Modhub.BackendId
	end
	StorageBar : Recipe<StorageBarParams>
	StorageBarFull : Recipe<StorageBarParams>

	record ModMemoryBarParams
		budgetMB : integer
		usageMB : integer
		deltaMB : integer
	end
	ModMemoryBar : Recipe<ModMemoryBarParams>

	getModPublishBackendId : function() : Modhub.BackendId
	getLocalBackendId : function() : Modhub.BackendId

	checkModManagerAccess : function(windowApi : Builtin.WindowAPI) : boolean

end

recordDef = false
