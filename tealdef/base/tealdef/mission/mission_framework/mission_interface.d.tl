recordDef = true

global record MissionInterface
	enum GameScriptMode
		"GuideSystem"
		"Mission"
	end
	record CaptureParams
		gameScriptMode : GameScriptMode
	end

	record MissionSavegameUtil
		updateTownBuildings : function()
		updateMaintenanceCost : function()
		updateIndustriesPlayerOwned : function(except? : {Engine.Entity})
	end

	record MissionLegacyUtil
		currentVersion : integer
		updateLegacyState : function(missionState : MissionState)
	end

	record TaskVTable<S, P>
		getGenericParams : function() : GenericTaskParams
		getSpecificParams : function() : P

		onComplete : function(TaskContext<S, P>, MissionTaskApi)
		getTaskInfo : function(TaskContext<S, P>) : TaskInfo
		getGuideInfo : function(TaskContext<S, P>) : GuideInfo
		getTaskScript : function() : TaskScript<S, P>

		needTaskDeletion : function() : boolean
	end

	record TaskConfig
		-- onCompleteScriptFn : string
		-- onCompleteScriptFnParams : any
		-- getTaskInfoScriptFn : string
		-- getTaskInfoScriptFnParams : any

		getVTableScriptFn : string
		getVTableScriptFnParams : any
		uniqueKey : string -- key created as bootstrapper"||"unique-key-inside-bootstrapper
	end

	record TaskProgressData
		record Counter
			current : integer
			max : integer
		end
		enum Style
			"Good"
			"Neutral"
			"Bad"
		end

		iconPath : string
		cargoTypeRes : ResName
		bool : boolean
		text : string
		dynamicText : string
		counter : Counter
		percentage : number -- range: 0.0 - 1.0
		progressBar : boolean
		style : Style
		townRatingKey : TownRatingKey
		entity : Engine.Entity
	end

	record BootstrapDesc
		bootstrapScriptFn : string
		bootstrapScriptFnParams : string
	end

	record MissionSoundtrack
		--- describe a single track of the tracklist
		record Track
			--- the name of the track, this is optional
			name : string
			--- the path to the track file, this is required
			file : string
			--- when true, repeats a single track
			--- default: "false" 
			enableRepeat : boolean
		end

		--- a mode that controls how a tracklist is added to the music player
		enum AddMode
			--- pushes the given tracklist on top of the current tracklist; when the tracklist ends, resumes the previous tracklist.
			"add"
			--- replaces the current tracklist with the given tracklist.
			"set"
		end

		--- the mode to use when adding the tracklist to the music player
		--- default: "set"
		mode : AddMode
		--- when true, repeats the entire tracklist
		--- default: "true"
		enableRepeat : boolean
		--- the list of tracks to play
		tracks : {Track}
	end

	enum HighlightStyle
		"Circle"
		"Square"
		"Mask"
	end

	record GenericTaskParams
		isBonusTask : boolean
		medals : { string : boolean }
		stars : { string : boolean }
		visibilityRules : {string : boolean}
		enableRules : {string : boolean}
		highlightRules : {string : HighlightStyle}
		omitNotificationOnComplete : boolean
		startSoundtrack : string
		soundtrack : MissionSoundtrack
		playlistOverride : ResName
		disableGuideSystem : boolean

		allowBuyVehicles : { string : integer } -- todo, also enable accounting for existing vehicles
		allowBuyVehicleGroups : { string : { { string }, integer } } -- id, -> modelnames, count
		lockedVehicles : { Engine.Entity } -- entity ids that may not be sold

		notificationFilter : {string : boolean}
		menuFilter : GameContext.Filters.MenuFilter
		vehicleFilter : GameContext.Filters.VehicleFilter
		selectorEntityFilter : {Engine.Entity : boolean}
		disableFeatures : { DisableFeatures : boolean }
		spawnGuide : {string}

		requiredTaskToComplete : string -- taskkey <- mission_task_util.makeTaskKey

		allowSimultaneousUiTasks : {string} -- taskkey <- mission_task_util.makeTaskKey

		financialReward : integer
		showInHistory : boolean
		showInGuiWithoutName : boolean
		suppressAutoOpen : boolean
	end

	record GenericTaskState
		uid : string
		config : TaskConfig

		acceptedTime : number
		spawnTime : number
		guiSpawnTime : number

		completedTime : number

		optionDecision : any -- decision in case getTaskInfo() offered options

		progress : TaskProgressData
		subTasksProgress : { TaskProgressData }

		record InstructionQueueEntry
			enum InstructionState
				"Pending"
				"Playing"
				"Complete"
			end

			instructionKey : string
			param : any

			state : InstructionState
		end
		instructionsQueue : {InstructionQueueEntry}

		-- the task's own TaskInfo.instructionData, which is played directly by the gui and never enters instructionsQueue
		taskInstructionState : InstructionQueueEntry.InstructionState

		record GuideQueueEntry
			enum GuideState
				"Pending"
				"Triggered"
			end
			guideKey : string
			state : GuideState
		end
		guideQueue : {GuideQueueEntry}

		-- gui time at which a pending guideQueue fires even though the task's instruction never started
		guideTimeoutTime : number
	end

	record TaskState<TaskSpecificState, TaskSpecificParams>
		type : string
		-- genericParams : GenericTaskParams
		-- params : TaskSpecificParams
		specific : TaskSpecificState
		genericState : GenericTaskState
	end

	record MissionState
		tasks : {TaskState<any, any>}
		nextUid : integer
		version : integer
		bootTypes : {string : boolean}
		nonBulldozableEntities : {Engine.Entity : boolean}
		notificationFilter : {string : boolean}
		needPauseNotifications : boolean
		notificationsArePaused : boolean
		guiTimeSeconds : number
		isComplete : boolean
		lastCompletedTime : number
		isTutorialActive : boolean
	end

	record MissionTaskApi
		addTask : function(taskConfig : TaskConfig)
		sendTaskEvent : function(eventName : string, params : any)
		getTaskState : function(uniqueTaskKey : string) : TaskState<any, any>
	end

	record MissionTaskReadOnlyApi
		getTaskState : function(uniqueTaskKey : string) : TaskState<any, any>
		getLastCompletedTime : function() : number
		hasPendingGuide : function() : boolean
	end

	record DeferredTaskApi
		sendTaskEvent : function(eventName : string, params : any)
		getTaskState : function(uniqueTaskKey : string) : TaskState<any, any>
	end

	record TaskDesc
		scriptFile : string
	end

	record PosRadius
		pos : {number}
		radius : number
	end

	record Marker
		key : string
		position : {number, number, number}
		entity : Engine.Entity
		type : string
		scaling : number
		isSelectable : boolean
		fireSelectEntity : boolean
	end

	record Zone
		key : string
		polygon : PolygonUtil.Polygon
		circle : MissionInterface.PosRadius
		draw : boolean
		getDrawColor : function() : Vec4f
		playAnimation : boolean
		prohibitBuilding : boolean
		zOffset : number
	end

	record GuideInfo
		enum Position
			"Above"
			"Below"
			"Right"
			"Left"
		end

		enum FreePosition
			"High"
			"Low"
		end

		record Target
			idOrTag : string
			position : Position
		end

		name : string
		text : string
		textGamepad : string
		image : string
		imageGamepad : string
		caption : string
		targets : {Target}
		free : boolean
		freePosition : FreePosition
	end

	record TaskInfo
		record NotificationInput
			missionTaskKey : string
			financialReward : integer
		end

		record Paragraph
			text : string
			textMouse : string
			textGamepad : string
		end
		record Option
			text : string
			key : any
		end
		record LinkDef
			entity : Engine.Entity
			location : PosRadius
			getEntity : function() : Engine.Entity
			getLocation : function() : MissionInterface.PosRadius
		end
		links : {string : LinkDef}

		record SubTaskInfo
			name : string
			description : string
			progress : TaskProgressData
		end

		name : string
		paragraphs : { Paragraph }
		options : { Option }
		camera : {LinkDef}

		progress : TaskProgressData
		subTasks : { SubTaskInfo }

		instructionData : MissionDialogueData.InstructionData

		makeInstructionData : function(instructionKey : string, param? : any) : MissionDialogueData.InstructionData
		showTaskInGuiWithoutName : boolean
	end

	record ProposalHandlerResult
		error : string
		warning : string
		priority : number
		isWhitelist : boolean
	end

	record TaskContext<TaskSpecificState, TaskSepcificParams>
		state : TaskSpecificState
		genericState : GenericTaskState
		params : TaskSepcificParams
		guiTimeSeconds : number
	end

	interface TaskScript<TaskSpecificState, TaskParams>
		taskScriptName : string
		disableGuideSystem : boolean

		-- apply legacy handling for the task (use return value in case state is not a table and thus cannot be updated inplace)
		handleLegacy : function(ctx : TaskContext<TaskSpecificState, TaskParams>, oldVersion : integer) : TaskContext<TaskSpecificState, TaskParams>

		-- prepare the initial state when attempting to spawn (return nil to prevent spawning)
		onSpawn : function(TaskParams, guiTimeSeconds : number) : TaskSpecificState | nil
		onStart : function(state: TaskContext<TaskSpecificState, TaskParams>)

		getInfo : function(state: TaskContext<TaskSpecificState, TaskParams>) : TaskInfo

		isComplete : function(state: TaskContext<TaskSpecificState, TaskParams>) : boolean
		onComplete : function(state: TaskContext<TaskSpecificState, TaskParams>, missionTaskApi : MissionTaskApi)

		onUpdate : function(ctx : TaskContext<TaskSpecificState, TaskParams>, readOnlyApi : MissionTaskReadOnlyApi)
		handleEvent : function(src : string, id : string, name : string, param : any, ctx : TaskContext<TaskSpecificState, TaskParams>, missionTaskApi : MissionTaskApi) : any
		guiHandleEvent : function(src : string, id : string, name : string, param : any, ctx : TaskContext<TaskSpecificState, TaskParams>, taskApi : DeferredTaskApi) : any
		guiUpdate : function(ctx : TaskContext<TaskSpecificState, TaskParams>, taskApi : DeferredTaskApi)
		guiHandleProposal : function(id : string, name : string, param : ProposalEventData, isApply : boolean, ctx : TaskContext<TaskSpecificState, TaskParams>, taskApi : DeferredTaskApi) : ProposalHandlerResult

		-- Opportunity to schedule UI things (i.e. cutscene/dialogue) on task "start", for which other tasks should wait.
		-- If you do so, return true to indicate no other onGuiKickOff shall be called in this frame.
		-- Exception: A new tasks's onGuiKickOff() can still be called if an already active task lists this inside its genericParams.allowSimultaneousUiTasks.
		onGuiKickOff : function(ctx : TaskContext<TaskSpecificState, TaskParams>, taskApi : DeferredTaskApi) : boolean

		getMarkers : function(ctx: TaskContext<TaskSpecificState, TaskParams>) : {Marker}
		getZones : function(ctx: TaskContext<TaskSpecificState, TaskParams>) : {Zone}
		getNonBulldozableEntities : function(ctx: TaskContext<TaskSpecificState, TaskParams>) : {Engine.Entity}
		getProtectedEntities : function(ctx: TaskContext<TaskSpecificState, TaskParams>) : {Engine.Entity : GameContext.Filters.ProtectionConfig|boolean}
		getSelectorEntityFilter : function(ctx: TaskContext<TaskSpecificState, TaskParams>) : {Engine.Entity : boolean}

		getVisibilityRules : function(TaskContext<TaskSpecificState, TaskParams>) : {string : boolean}
		getEnableRules : function(TaskContext<TaskSpecificState, TaskParams>) : {string : boolean}
		getHighlightRules : function(TaskContext<TaskSpecificState, TaskParams>) : {string : MissionInterface.HighlightStyle}
	end

end

recordDef = false
