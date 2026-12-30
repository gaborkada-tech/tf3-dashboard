recordDef = true

global record EmissionDb
	noise : number -- in db (decibel)
	pollution : number
	radius : number
	pollutionRadius : number
end

global record EmissionMetadata
	constructionDesc : MetadataAccessor<ConstructionDescMetadata, EmissionDb>
	subconstructionInstance : MetadataAccessor<SubconstructionInstanceMetadata, {EmissionDb}>
end

global record EmissionConfig
	noiseLowerBoundDB: number
	noiseUpperBoundDB: number
	noiseNumSteps: integer
	
	pollutionLowerBoundDB: number
	pollutionUpperBoundDB: number
	pollutionNumSteps : integer

	noiseRatingLowerBoundDB : number
	noiseRatingUpperBoundDB : number
	noiseRatingRandomOffsetMinMax : {number, number}

	pollutionRatingLowerBoundDB : number
	pollutionRatingUpperBoundDB : number
	pollutionRatingRandomOffsetMinMax : {number, number}

	pollutionRatingAreaMinSquareKm : number
	pollutionRatingAreaMaxSquareKm : number

	emissionReductionPerEcoLevel : number
end

recordDef = false
