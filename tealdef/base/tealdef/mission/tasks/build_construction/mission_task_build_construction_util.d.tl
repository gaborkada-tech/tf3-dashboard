recordDef = true

global type MissionInterface

global record BuildConstructionUtil

	record ProposalHandlerConfig
		proposalApply : BuildConstructionUtil.HandleProposalEventConfig<any> -- to detect success
		proposalFilter : BuildConstructionUtil.HandleProposalEventConfig<any> -- to disallow stuff
		proposalFilterWhitelist : boolean -- controls how multiple proposal handlers are combined
	end

	makeProposalHandlerFilterApply : function(filterApply : BuildConstructionUtil.HandleProposalEventConfig<any>, whitelist : boolean) : ProposalHandlerConfig

	record HandleProposalEventParams<TaskContext>
		id : string
		name : string
		param : ProposalEventData
		isApply : boolean

		ctx : TaskContext
	end

	record HandleProposalEventConfig<TaskContext>
		checkStreetTerminalBuilderId : function(HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean -- return true if builder is ok, false/nil to skip, or if you like a specific message
		checkBuilderId : function(HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean -- return true if builder is ok, false/nil to skip, or if you like a specific message
		checkConstruction : function(HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean
		checkSignal : function(HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean
		checkSignalLocation : function(HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean
		checkSignalDirection : function(HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean
		checkStop : function(HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean
		checkStopLocation : function(HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean
		checkSnapping : function(HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean
		checkLocation : function(HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean
		checkRestrictedArea : function(HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean
	end

	checkStreetTerminalBuilderId : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>, failureResult : MissionInterface.ProposalHandlerResult) : boolean
	makeCheckStreetTerminalBuilderId : function(failureResult : MissionInterface.ProposalHandlerResult) : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>) : boolean

	checkConstructionBuilderId : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>, failureResult : MissionInterface.ProposalHandlerResult) : boolean
	makeCheckConstructionBuilderId : function(failureResult : MissionInterface.ProposalHandlerResult) : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>) : boolean


	checkSignal : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams, failureResult : MissionInterface.ProposalHandlerResult) : MissionInterface.ProposalHandlerResult | boolean
	makeCheckSignal : function(failureResult : MissionInterface.ProposalHandlerResult) : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean

	checkSignalLocation : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams, baseEdgeEntities : {Engine.Entity}, failureResult : MissionInterface.ProposalHandlerResult) : MissionInterface.ProposalHandlerResult | boolean
	makeCheckSignalLocation : function(baseEdgeEntities : {Engine.Entity}, failureResult : MissionInterface.ProposalHandlerResult) : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean

	checkSignalDirection : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams, baseEdgeEntitiesAndLeft : {Engine.Entity : boolean}, failureResult : MissionInterface.ProposalHandlerResult) : MissionInterface.ProposalHandlerResult | boolean
	makeCheckSignalDirection : function(baseEdgeEntitiesAndLeft : {Engine.Entity : boolean}, failureResult : MissionInterface.ProposalHandlerResult) : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean

	checkStop : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams, failureResult : MissionInterface.ProposalHandlerResult) : MissionInterface.ProposalHandlerResult | boolean
	makeCheckStop : function(failureResult : MissionInterface.ProposalHandlerResult) : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean

	checkStopLocation : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams, baseEdgeEntities : {Engine.Entity}, failureResult : MissionInterface.ProposalHandlerResult) : MissionInterface.ProposalHandlerResult | boolean
	makeCheckStopLocation : function(baseEdgeEntities : {Engine.Entity}, failureResult : MissionInterface.ProposalHandlerResult) : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean


	-- { error = _("MISSION_PROPOSAL_FEEDBACK_NOT_A_CARGO_ROAD_STATION") }
	checkConstruction : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams, conFileName : string, hasCargoPlatform : boolean, failureResult : MissionInterface.ProposalHandlerResult, customCheck? : function(Proposal.ConstructionEntity) : boolean) : MissionInterface.ProposalHandlerResult | boolean
	makeCheckConstruction : function(conFileName : string, hasCargoPlatform : boolean, failureResult : MissionInterface.ProposalHandlerResult, customCheck? : function(Proposal.ConstructionEntity) : boolean) : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean

	-- { error = _("MISSION_PROPOSAL_FEEDBACK_NOT_CONNECTED_TO_CROSSING") }
	checkSnapping : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams, snapAnyOf : {Engine.Entity}, failureResult : MissionInterface.ProposalHandlerResult) : MissionInterface.ProposalHandlerResult | boolean
	makeCheckSnapping : function(snapAnyOf : {Engine.Entity}, failureResult : MissionInterface.ProposalHandlerResult) : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean

	-- { error = _("MISSION_PROPOSAL_FEEDBACK_NOT_IN_OUTLINED_AREA") }
	-- targetDist = 20
	checkLocation : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams, targetPosX : number, targetPosY : number, targetMaxDist : number, failureResult : MissionInterface.ProposalHandlerResult) : MissionInterface.ProposalHandlerResult | boolean
	makeCheckLocation : function(targetPosX : number, targetPosY : number, targetMaxDist : number, failureResult : MissionInterface.ProposalHandlerResult) : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean
	makeCheckLocations : function( tagetPositions : { { number, number } }, targetMaxDist : number, failureResult : MissionInterface.ProposalHandlerResult) : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean

	checkRestrictedArea : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams, areas : {PolygonUtil.Polygon}, failureResult : MissionInterface.ProposalHandlerResult, allowStreetTerminalBuilder? : boolean) : MissionInterface.ProposalHandlerResult | boolean
	makeRestrictedArea : function(areas : {PolygonUtil.Polygon}, failureResult : MissionInterface.ProposalHandlerResult, allowStreetTerminalBuilder? : boolean) : function<TaskContext>(event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>) : MissionInterface.ProposalHandlerResult | boolean


	-- this is the 'master' function for 'builder.proposalCreate'
	handleConstructionProposal : function<TaskContext>(
		event : BuildConstructionUtil.HandleProposalEventParams<TaskContext>,
		config : HandleProposalEventConfig<TaskContext>,
		taskApi : MissionInterface.DeferredTaskApi, -- if set and event.isApply==true, sendEvent("Complete", resultingEntity) is called when successConfig passes
		isWhitelist : boolean
	) : MissionInterface.ProposalHandlerResult

end

recordDef = false
