recordDef = true

global record CompaniesGrowthState
	record CompanyData
		experience : integer
		level : integer
		potentialLevel : integer
		ticketPriceMultiplier : number
	end
	companyState : {Engine.Entity : CompanyData}
end

global record CompanyProgressionUtil
	getXpNeededForRank: function(basePopulation : integer, rank : integer) : integer
	getMaxRank: function() : integer
	getTicketPriceMultiplierForLevel: function(level : integer) : number
	getExtraPermits : function(companyData : CompaniesGrowthState.CompanyData) : {ResName : integer}
	getNumberOfExtraPermits : function(companyData : CompaniesGrowthState.CompanyData, permitKey : ResName) : integer
	getCompanyProgressionState : function(entity : Engine.Entity) : CompaniesGrowthState.CompanyData

	--- return: current level, fraction/percentage reached of current level, experience needed for current level, experience needed for next level
	getLevelAndFraction : function(basePopulation : integer, exp : integer) : integer, number, integer, integer
end

global record CompanyGrowthConfig
	enforcedLevel : integer -- default/vanilla is nil
	ticketPriceMultiplierAtMaxLevel : number
end

recordDef = false
