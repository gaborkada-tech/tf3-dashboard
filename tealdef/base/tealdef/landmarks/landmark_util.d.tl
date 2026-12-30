recordDef = true

global record LandmarkEngineUtil
	record TownBonuses
		record LandmarksModifierValue
			value : number
			landmarks : {Engine.Entity}
		end
		xpIncrease : LandmarksModifierValue
		trafficRatingIncrease : LandmarksModifierValue
		reputationRecoveryBoost : LandmarksModifierValue
		carrierModifiers : {string : {string : LandmarksModifierValue}}
	end
	collectTownGrowthMetadata : function(constructionEntity : Engine.Entity, construction : Engine.Component.Construction, townBoni : {Engine.Entity : TownBonuses}, singleTown? : Engine.Entity)
	collectVehiclesBonusesMetadata : function(constructionEntity : Engine.Entity, construction : Engine.Component.Construction, townBoni : {Engine.Entity : TownBonuses}, singleTown? : Engine.Entity)
	getTownBonuses : function(includeTownGrowth : boolean, includeVehicles : boolean, town : Engine.Entity) : TownBonuses
end

recordDef = false
