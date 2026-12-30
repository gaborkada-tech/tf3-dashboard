recordDef = true

global record CompanyStaticUtil

record PerkDescription
	name : string
	description : string
	icon : IconWithAvailability
	permitKey : ResName
	permits : integer -- how often can it be built? (nil means unlimited)
	isNewUnlock : boolean
	cooldownInSeconds : number
	recycle : boolean -- re-gain permits after bulldozing
	category : CompanyMetadata.ConstructionDesc.PerkCategory
	numbers : ConstructionDescReactUtil.Numbers
end

record RankDescription
	level : integer
	role : string
	requiredExp : integer
	perks : {PerkDescription}
end

record PermitKeyDesc
	name : string
	rankAndPermits : {{integer, integer}}
	cooldownInSeconds : number
end

getRole : function(companyLevel : integer) : string

-- get name of the permitKey (if nil is returned, use construction as key)
getPermitKeyName : function(permitKey : ResName) : string

-- get permit key definition as stored in the resource
getPermitKeyDesc : function(permitKey : ResName) : PermitKeyDesc

-- note: this is cached and thus cheap (for each key, returns list of {level, total permits up to and including level}
getExtraPermitsAggregatedPerRank : function() : {string : {{integer, integer}}}

getMinRankConsideringPermits : function(companyMeta : CompanyMetadata.ConstructionDesc) : integer

getAllRanksConsideringPermits : function(companyMeta : CompanyMetadata.ConstructionDesc) : { integer }
end


recordDef = false
