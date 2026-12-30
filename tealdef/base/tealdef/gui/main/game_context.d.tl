recordDef = true

global type Notification

global record DialogueOverlayApi
	isPlaying : function() : boolean
	getPlayingForTask : function() : string

	areCreditsPlaying : function() : boolean
	stopCredits : function() : boolean

	abortCurrent : function()
	skipCurrentLine : function()
	enqueueUnlessExisting : function(taskUid : string, instructionKey : string, function() : MissionDialogueData.InstructionData)
end

global record CalloutApi
	record CalloutParamsT<R is IRecipeParamWithMeta>
		recipe : Recipe<R>
		recipeParam : R
		anchor : Vec2f
		
		parent : any -- any=ReactRefWrap (interfaces don't work)
		gravity : Vec2f --requires parent
		
		getPositionFn : function() : Vec2f --overrides automatic placement
		recipeParamCompareFn : function(R, R) : boolean -- overrides default compare

		delay : number -- default 0 seconds
		noRepeatedDelay : boolean -- default false, if true, the delay will not be applied if the callout is already open
	end

	open : function<R is IRecipeParamWithMeta>(CalloutParamsT<R>)
	close : function(any) -- any=ReactRefWrap (interfaces don't work)
end

global record GameContext
	record Filters
		record MenuFilter
			enabledItems : {string}
			disabledItems : {string}
			disabledParams : {string}
		end
		record VehicleFilter
			enabledVehicles : {string}
			disabledVehicles : {string}
		end
		record ProtectionConfig
			record Line
				stationGroups : {Engine.Entity : boolean}
			end
			line : Line
		end

		menuFilter : MenuFilter
		vehicleFilter : VehicleFilter
		protectedEntities : {Engine.Entity : ProtectionConfig|boolean}
		selectorEntityFilter : {Engine.Entity : boolean}
	end

	record NotificationCache
		accessNotificationCacheFn : function(Engine.Entity) : {Notification}
		persistingEntity2NotificationRef : ReactRefT<{Engine.Entity : {integer}}>
	end

	rendererComponent : ReactRefWrapApiT<Builtin.RendererComponentParam, Builtin.RenderComponentAPI>
	windowContainer : ReactRefWrapApiT<Builtin.WindowContainerDelegateParam, Builtin.WindowAPI>
	toolStack : ReactRefWrapApiT<Builtin.ToolStackParam, Builtin.ToolStackAPI>
	notificationCache : GameContext.NotificationCache
	metroMode : ReactStateT<boolean>
	preferredLayerConfig : ReactRefT<LayerConfig>
	dialogueOverlayRef : ReactRefWrapApi0<DialogueOverlayApi>
	calloutContainerRef : ReactRefWrapApi0<CalloutApi>
	filters : ReactRefT<Filters>
	disableFeatures : ReactRefT<{DisableFeatures : boolean}>
	refCompanyRank : ReactRefT<integer>


	focusGameBar : function()
end

global record GameSpeedApi
	isEnabled : function() : boolean
	getSpeed : function() : integer
	setSpeed : function(integer)
	togglePause : function()
	cycleSpeed : function()
end

global record BaseGUISaveData
	enum FilterState
		"Hidden"
		"Default"
	end
	record HUDFilter 
		preFilters : {Engine.ComponentType : FilterState}
		preFilterTvCarriers : {Carrier : FilterState}
		showIncome : boolean
		showCosts : boolean
		showEventIcons : boolean
		showCargoFlow : boolean
	end
	hudFilter : HUDFilter
end

recordDef = false
