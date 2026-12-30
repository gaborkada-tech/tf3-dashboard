recordDef = true

global record ConstructionSpecializationMetadata
	record SpecializationConfig
		specialization : string
	end

	constructionDesc : MetadataAccessor<ConstructionDescMetadata, ConstructionSpecializationMetadata.SpecializationConfig>
	getKey : function() : string

	moduleDesc : MetadataAccessor<ConstructionDescMetadata, string>
	getModuleKey : function() : string
end

recordDef = false
