recordDef = true

global record ConstructionConfigMetadata

	record ConstructionConfig
		level : integer
		numLevels : integer
		underConstructionMessage : string
		underConstructionDescription : string
		record Requirement
			cargoType : string
			amount : integer
		end
		record Stock
			type : string
			cargoType : ResName
			capacity : integer
		end
		record Effect
			carrier : string
			type : string
			value : number
		end
		effects : {Effect}
		requirements : {Requirement}
		stocks : {Stock}
		constructionFinishedSound : ResName
	end

	constructionDesc : MetadataAccessor<ConstructionDescMetadata, ConstructionConfigMetadata.ConstructionConfig>
	constructionInstance : MetadataAccessor<ConstructionInstanceMetadata, ConstructionConfigMetadata.ConstructionConfig>
	getKey : function() : string
end

recordDef = false
