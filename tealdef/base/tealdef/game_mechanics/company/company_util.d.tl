recordDef = true

global record CompanyUtil
	prospectionTimeMs: number
	prospectionIntervalTimeMs : number
	prospectionStartChance : number
	prospectionEndChance : number

	getActualPermitKey : function(constructionRes : ResName, metadata : ConstructionDescMetadata) : ResName
	getMaximumNumberOfPermits : function(companyProgress : CompaniesGrowthState.CompanyData, actualPermitKey : ResName, metadata : ConstructionDescMetadata) : integer, boolean
	getNumberOfPermitsForRank : function(companyProgress : CompaniesGrowthState.CompanyData, metadata : ConstructionDescMetadata) : integer, boolean

	record ItemDisableReason
		reason : string
		elapsedCooldownFraction : number
		category : string
		numRemaining : integer
	end
	record ConstructionDisableCacheData
		record CooldownState
			remainingMs : number
			elapsedFraction : number
		end

		companyRank : integer
		extraPermits : {ResName : integer}
		maximumPermits : {ResName : integer} -- contains extra permits
		consumedPermits : {ResName : integer}
		remainingPermitCooldown : {ResName : CooldownState}

		record ItemDisableCacheData
			numBuilt : integer
		end
		data : {ResName : ItemDisableCacheData}
	end
	getConstructionDisableCacheData : function(allDefs : {{ResName, ConstructionDescMetadata, string}}) : ConstructionDisableCacheData
	getConstructionDisableReason : function(constructionRes : ResName, metadata : ConstructionDescMetadata, cache : ConstructionDisableCacheData) : ItemDisableReason

	findStateIndex : function(CompaniesState, EntityUtil.EntityAndRevision) : integer
	getCompanyState : function(CompaniesState, Engine.Entity) : CompanyState
	setCompanyState : function(CompaniesState, Engine.Entity, CompanyState) : CompanyState
	externalGetCompanyState : function(Engine.Entity) : CompanyState
	externalGetCompaniesState : function() : CompaniesState
	getNeededPermitsForProposal : function(Proposal, ProposalData) : {ResName : integer}, {ResName : ConstructionDescMetadata}
	countUsedConstructionPermits : function(permitKeys : {ResName : any}) : {ResName : integer}

	getCompanyMetadataFromConstructionResource : function(constructionEntity : Engine.Entity) : CompanyMetadata.ConstructionDesc

	record CurrentCompanyState
		level : integer
		potentialLevel : integer
		experience : integer
	end
	getCurrentCompanyState : function() : CurrentCompanyState
	getBasePopulation : function() : integer -- note: This will never change during play
	computeWorldPopulation : function() : integer

	isConstructionLandmark : function(constructionEntity : Engine.Entity) : boolean
end

recordDef = false
