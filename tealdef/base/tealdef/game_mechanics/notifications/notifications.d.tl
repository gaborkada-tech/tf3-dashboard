recordDef = true

global type GameContext

global record NotificationGuiData
	enum Type
		"Info"
		"Caution"
		"Problem"
		"Opportunity"
		"Achievement"
		"Unknown" -- NOTE: fall-back value to avoid modding issues, should not be used on purpose
	end

	enum Status
		"Pending"
		"Failed"
	end

	title : string
	description : string
	icon : string
	hudIcon : string -- optional, if specified, for persistent notifications, a hud icon will be displayed above the according component carrying the entity
	lvmIcon : string -- optional, if specified, for persistent notifications, the issue will be displayed in the lvm for the according line/vehicle/...
	iconExplainTooltip : string -- optional, used to explain when hovering potential hud- or lvm icon
	previewImage : string --optional
	soundOnMount : {FilePath} -- optional, one of the provided will be played randomly
	wouldClick : function() : boolean -- optional
	onClick : function(stack : boolean, dryRun? : boolean) : boolean -- optional
	status : Status -- optional

	record Progress
		percentage : number
		text : string
		remainingDurationMs : number -- optional
	end
	progress : Progress -- optional
	progresses : {Progress}
end

global record NotificationSimType<T>
	updateData : function(T, any) : any
end

global record NotificationType<T>
	-- only use in recipe WITHOUT another DEPENDENT state (as *THIS provides already one or more!)
	-- use as last state in recipe, as the number of states provided might differ
	-- use localKey in parent recipe to ensure proper update
	useDataState : function(T, ?any) : NotificationGuiData
end

global record Notification
	type : string
	params : table
	notificationId : integer
	autoDismissDuration : integer -- NOTE: THIS IS NOT THE SAME AS "dismiss", this is basically a "hide" after a certain time
	simParams : any
end

global record PersistentNotifications
	record EntitiesAndParam
		entities : {EntityUtil.EntityAndRevision}
		param : any
	end
	entitiesAndParam : {EntitiesAndParam}
	type : string
	passOnlyParam : boolean
end

global record RemovePersistentNotifications
	entities : {EntityUtil.EntityAndRevision}
	type : string
end

global record DismissNotification
	id : integer
end

global record NotificationsState
	record Entry
		timestamp : integer
		notification : Notification
		persisting : {EntityUtil.EntityAndRevision} -- if #> 0, the notification will not be deleted with the history entry
		dismissed : boolean -- user input: dismiss via right mouse click on pop-up or toggle in log to hide it in popups
		expired : boolean -- not "active" anymore, (maximal, ie only iff tracked) visible in history log
		tracked : boolean -- if not ignored for popups/log then it is tracked for log and also shown there
		playedInitialSound : boolean
	end
	notifications : {integer : Entry}
	history : {integer}

	maxId : integer

	version : integer

	record Ignored
		-- Controls how the notification types in "types" are ignored (types not in the set are unaffected):
		--    true: no notification entry is created at all, so they are completely unobserved
		--          the filter in the notification log is disabled in this mode, as it controls the case below
		--    false: entries are still created, but dismissed and untracked, so they are hidden in the log and popup ridge
		--           while still showing up in EOWs, LVM and as HUD icons
		--           the log's filter can be used to change types with this level of ignorance
		-- Defaults to true when "updateIgnoredTypes" is sent without "ignoreFully".
		-- Note that whenver Ignored changes, that fully is set for the whole current state. It is advised to usually go with either strategy per "game".
		-- (I.e. default game is usually false, while missions might go with true.)
		fully : boolean
		-- set of notification type names to ignore (see "fully" for how)
		types : {string : boolean}
	end
	ignored : Ignored

	paused : boolean

	-----------------------------------------------------------------------
	-- very specific state params which should be split some day (in their own gs)

	noRoadConnectionUpdateTimestamp : integer

	record VehicleProblem
		problemSince : integer
	end
	vehicle2problem : { Engine.Entity : VehicleProblem }
	line2problemTimestamp : { Engine.Entity : integer }
	stationGroup2overflowResolvedTimestamp  : {Engine.Entity : integer }

	wastedVehicles : {Engine.Entity : boolean}
end

global record NotificationButtonParam
	gameCtx : GameContext
end

global record NotificationLogToolParam is ToolReactUtil.IToolParam
	record FilterState
		category : NotificationGuiData.Type
		displayIndex : integer -- 1 = history, 2 = active
	end

	gameCtx : GameContext
	onClose : function()
	storeFilterState : function(FilterState)
	initialFilterState : FilterState
end

recordDef = false
