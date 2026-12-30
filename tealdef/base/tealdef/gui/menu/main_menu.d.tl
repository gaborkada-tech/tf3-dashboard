recordDef = true

global enum Page 
	"Main"

	"NewGame"
	"SaveGame"
	"NewGameOrMapSettings"

	"ModManager"
	"LoadGame"
	"Campaign"
	"Tutorial"
	"MapEditor"

	"Achievements"
	"Settings"
	"Credits"

	"LicensePage"
	"ReleaseNotes"
	"ProgressPage"

	-- "Splash"
end

global enum NewOrLoadPage
	"NewOrLoadMain"
	"NewOrLoadAdvanced"
	"NewOrLoadMods"
end

global record CommonMenuParams
	setPage : function(Page, params? : any)
	showReleaseNotes : function(fadeIn? : boolean, closeCallback? : function(), pos? : Vec2f)
	windowContainer : ReactRefWrapApiT<Builtin.WindowContainerDelegateParam, Builtin.WindowAPI>
	calloutContainerRef : ReactRefWrapApi0<CalloutApi>
	setBlockedForModal : function(blocked : boolean)
	onClose : function()
	inGame : boolean

	getDLCModState : function() : GameEditionTextParam
	triggerBackgroundEvent : function(pos : Vec2f, forceR? : boolean, forceG? : boolean, forceB? : boolean, forceA? : boolean)
	triggerBackgroundEventBig : function(pos? : Vec2f)

	enum FadeInMode
		"Invisible"
		"FadeIn"
	end
	fadeIn : FadeInMode
end

global record GroupId 
	name : string
	prefix : string
end

global record SaveGroup
	mostRecent : SaveGameInfo
	mostRecentIndex : integer
	saves : {SaveGameInfo}
	groupName : GroupId
end

global record GameEditionTextParam
	hasDeluxeDLC : boolean
	hasPreorderDLC : boolean
end

global record ReleaseNoteData
	record InfoItem
		title : string
		description : string
		image : string
		preferShaderQuadOverImage : boolean
		leftImage : boolean
		filterOutVendor : {string}
		filterOutPlatform : {string}
		alignment : string
		scrollable : boolean
		background : boolean
	end

	infoItemsPerPage : integer
	updateMessageID : integer
	title : string
	infoItems : {InfoItem}
end

global record ProgressData
	mission : ResName
	saveGameId : SaveGameId
end

global record MissionPageContentParam
	campaign : string
	mission : string
	onLoad : function(onMount : function())
end

global interface IMenuPageParam
	commonParams : CommonMenuParams
	interface ISpecificParam
	end
	params : ISpecificParam
end

global record CampaignParam
	campaign : string
	mission : string
	showEditorsNote : boolean
end

global record ProgressPageMissionParam
	mission : ResName
	saveGameId : SaveGameId
	onMount : function()
end

global record MainPageParam
	startWithReleaseNotes : boolean
end

global record MenuPageParam<P is IMenuPageParam.ISpecificParam> is IMenuPageParam
	params : P
end

recordDef = false
