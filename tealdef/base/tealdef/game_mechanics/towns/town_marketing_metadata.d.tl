recordDef = true

global record TownMarketingMetadata
	record ConstructionDesc
		durationMs : integer
		lineCostFactor : number
	end

	constructionDesc : MetadataAccessor<ConstructionDescMetadata, TownMarketingMetadata.ConstructionDesc>
	getKey : function() : string
end

recordDef = false
