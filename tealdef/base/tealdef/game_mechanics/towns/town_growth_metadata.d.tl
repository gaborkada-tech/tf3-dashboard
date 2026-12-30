recordDef = true

global record TownGrowthMetadata
	record ConstructionDesc
		xpIncrease : number
		trafficRatingIncrease : number
		reputationRecoveryBoost : number
	end
	record ConstructionInstance
		xpIncrease : number
		trafficRatingIncrease : number
		reputationRecoveryBoost : number
	end

	constructionDesc : MetadataAccessor<ConstructionDescMetadata, TownGrowthMetadata.ConstructionDesc>
	constructionInstance : MetadataAccessor<ConstructionInstanceMetadata, TownGrowthMetadata.ConstructionInstance>
	getKey : function() : string
end

global record TownLevelNotificationInput
	townEntity : EntityUtil.EntityAndRevision
	level : integer
end

global record TownLevelNotificationSimInput
	townName : string
end

recordDef = false
