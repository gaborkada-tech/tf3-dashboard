recordDef = true

global record ProspectionMetadata
	record ConstructionDesc
		company : CompanyMetadata.ConstructionDesc -- configuration when constructing this via the prospection tool (independent of when building e.g. via sandbox)
	end

	constructionDesc : MetadataAccessor<ConstructionDescMetadata, ProspectionMetadata.ConstructionDesc>
end

recordDef = false
