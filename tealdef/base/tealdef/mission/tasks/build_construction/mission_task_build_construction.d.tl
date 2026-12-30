recordDef = true

global record MissionTaskBuildConstruction is MissionInterface.TaskScript<MissionTaskBuildConstruction.State, MissionTaskBuildConstruction.Params>

	record Params
		proposalHandler : BuildConstructionUtil.ProposalHandlerConfig
		getProposalHandlerData : function() : any
		makeProposalHandler : function(data : any) : BuildConstructionUtil.ProposalHandlerConfig -- receives result of getProposalHandlerData
		zones : {MissionInterface.Zone}
		getZones : function() : {MissionInterface.Zone}
		getEntitiesToDraw : function() : {Engine.Entity}
		initialAngle : number
		minCount : integer
		getMinCount : function() : integer
	end

	record State
		minCount : integer
		resultEntities : {Engine.Entity}
		signalsFound : integer
		proposalHandlerData : any
	end
end

recordDef = false
