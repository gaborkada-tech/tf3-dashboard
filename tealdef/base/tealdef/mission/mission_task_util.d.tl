recordDef = true

global type MissionLocalization = {{Engine.Entity, string}}

global record MissionTaskUtil

	record FollowupDef
		taskKey : string
		condition : function(MissionInterface.TaskContext<any,any>, function(string) : MissionInterface.TaskState<any, any>)
	end

	record StaticTaskInfo
		isBonusTask : boolean
		taskScript : MissionInterface.TaskScript<any, any>
		taskKey : string
		taskParams : any
		medals : {string : boolean}
		stars : {string : boolean}
		visible : {string}
		invisible : {string}
		enabled : {string}
		disabled : {string}
		highlightRules : {{string, MissionInterface.HighlightStyle}}
		taskInfo : MissionInterface.TaskInfo -- Only to be used in a mission
		guideInfo : MissionInterface.GuideInfo -- Only to be used in the guide system
		omitNotificationOnComplete : boolean
		disableGuideSystem : boolean
		startSoundtrack : string
		soundtrack : MissionInterface.MissionSoundtrack
		playlistOverride : ResName
		allowBuyVehicles : { string : integer } -- (modelname -> count, minCount)
		allowBuyVehicleGroups : { string : { { string }, integer } } -- id, -> modelnames, count
		lockedVehicles : { Engine.Entity } -- entity ids that may not be sold
		followup : { FollowupDef }
		vehicleFilter : GameContext.Filters.VehicleFilter
		notificationFilter : {string :  boolean}
		menuFilter : GameContext.Filters.MenuFilter
		selectorEntityFilter : {Engine.Entity : boolean}
		disableFeatures : { DisableFeatures : boolean }
		requiredTaskToComplete : string -- taskkey <- mission_task_util.makeTaskKey
		allowSimultaneousUiTasks : {string}  -- taskkey <- mission_task_util.makeTaskKey
		spawnGuide : {string}

		showInHistory : boolean
		suppressAutoOpen : boolean
		financialReward : integer
	end

	makeTaskKey : function(taskKey : string, root : string) : string
	makeJoinParams : function(keys : {string}, root : string, showProgress? : boolean) : MissionTaskJoin.Params
	locationButDistance : function(entity : Engine.Entity, distance : number) : MissionInterface.PosRadius
	disallowAllVehicles : function(models : {any : string}) : { string : {integer, integer} }

	makeBoundingSphereFromEntity : function(entity : Engine.Entity) : MissionInterface.PosRadius
	mergeBoundingVolumes : function(entities : {Engine.Entity}, radiusOffset? : number) : MissionInterface.PosRadius
	mergeAreas : function(areas : {MissionInterface.PosRadius}, radiusOffset? : number) : MissionInterface.PosRadius

	extractGenericParams : function(taskKey : string, getTaskData : function(string) : StaticTaskInfo ) : MissionInterface.GenericTaskParams
	getTaskInfo : function(taskKey : string, ctx : MissionInterface.TaskContext<any, any>, getTaskData : function(string) : StaticTaskInfo) : MissionInterface.TaskInfo

	getNonBulldozableEntitiesFromParams : function(params : table) : {Engine.Entity}
end

recordDef = false
