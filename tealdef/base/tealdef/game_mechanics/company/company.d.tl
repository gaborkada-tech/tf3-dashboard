recordDef = true

global record CompanyState
	record SpawnIndustry
		townEntity : EntityUtil.EntityAndRevision
		types : {string}
		permitKey : ResName
		cargoType : ResName
		initiatedTimestamp : integer
		attempts : integer
	end

	companyEntity : EntityUtil.EntityAndRevision
	consumedPermits : {ResName : {integer}} -- for each permit, list of timestamps when it was consumed
	pendingProspections : {SpawnIndustry}
end

global record CompaniesState
	companyStates : {CompanyState}
	basePopulation : integer
	version : integer
end

global record CompanyRankUpNotificationParams
	companyEntity : Engine.Entity

	rank : integer
end

global record CompanyProspectionNotificationParams
	companyEntity : Engine.Entity
	townEntity : EntityUtil.EntityAndRevision
	cargoType : ResName
	
	start : boolean
	resultEntity : EntityUtil.EntityAndRevision -- nil if failed

	initiatedTimestamp : integer
end

global record CompanyProspectionNotificationSimParams
	townEntityName : string
end

global record CompanyMarketingNotificationParams
	companyEntity : Engine.Entity
	townEntity : EntityUtil.EntityAndRevision

	initiatedTimestamp : integer
	totalDurationMs : integer
	
	start : boolean
end

global record CompanyMarketingNotificationSimParams
	townEntityName : string
end

global record CompanyGreenifyNotificationParams
	companyEntity : Engine.Entity
	constructionEntity : EntityUtil.EntityAndRevision
	ecoLevel : integer
end

global record CompanyGreenifyNotificationSimParams
	constructionEntityName : string
end

global record CompanyLegacyUtil
	currentVersion : integer
	updateLegacyState : function(companiesState : CompaniesState)
end

global record CompanyToolParam is ToolReactUtil.IToolParam
	enum TabKey
		"Company"
		"Achievements"
	end
	initialTabKey : TabKey
	unlockRank : integer
	allCompanyDefinitionsCacheRef : ReactRefT<{ConstructionDefinition}>
end

global record Exploration
	permitKey : ResName
	rankAndPermits : {{integer , integer}} -- {{rank, times}}
	requiredTags : {string}
	cargoType : ResName
	icon : ResName
	lockedIcon : ResName
	previewIcon : ResName
	menuCategory : ModelMetadata.MenuCategory
end

recordDef = false
