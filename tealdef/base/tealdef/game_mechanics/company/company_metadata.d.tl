recordDef = true

global type ConstructionDescReactUtil

global record CompanyMetadata
	record ConstructionDesc
		enum PerkCategory
			"HQ"
			"LANDMARK"
			"MECHANICS"
			"PROSPECTION"
		end

		companyRank : integer
		headquarters : boolean
		maxCompanyRank : integer
		permitKey : ResName
		rankAndPermits : {{integer , integer}} -- {{rank, times}}
		perkCategory : PerkCategory
		cargoTypes : {ResName}
		numbers : ConstructionDescReactUtil.Numbers

		record CustomLandmarkTab
			name : string
			description : string
			sortKey : integer
		end
		customLandmarkTab : CustomLandmarkTab
	end

	record ConstructionInstance
		permitKey : ResName
	end

	record Savegame
		level : integer
	end

	constructionDesc : MetadataAccessor<ConstructionDescMetadata, CompanyMetadata.ConstructionDesc>
	constructionInstance : MetadataAccessor<ConstructionInstanceMetadata, CompanyMetadata.ConstructionInstance>
	savegameScript : MetadataAccessor<SavegameScriptMetadata, CompanyMetadata.Savegame>
	getKey : function() : string
end

recordDef = false
