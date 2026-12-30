recordDef = true

global record EmissionConfigMeta
	noise : number
	pollution : number
end

global record EmissionConfigMetadata
	constructionDesc : MetadataAccessor<ConstructionDescMetadata, EmissionConfigMeta>
	subconstructionInstance : MetadataAccessor<SubconstructionInstanceMetadata, {EmissionConfigMeta}>
end

recordDef = false
