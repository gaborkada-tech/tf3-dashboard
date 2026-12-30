recordDef = true

global record TownsGrowthState
	record TownData
		experience : integer
		initialLevel : integer
		level : integer
		cargoDelivered : boolean
		record AddedExperience
			rawExperience : integer
			multipliedExperience : integer
		end
		accumulatedExperience : {string : {integer : TownsGrowthState.TownData.AddedExperience}} -- per category (cargo, passenger) and tier
	end
	townState : {Engine.Entity : TownData}
	cargoDemandsSorted : {CargoTypeId}
	disabledCelebratoryFireworks : boolean
end

global record TownCargoUtil
	growthPerTick : number
	levelUpSizeFactor : number
	levelUpFactorRange : number
	townExpScaling : number
	authority2xpFactor : {RatingLevel : number}

	ensureState : function(scriptState : TownsGrowthState, townEntity : Engine.Entity)

	getTownCargoState : function(entity : Engine.Entity) : TownsGrowthState.TownData

	--- return: current level, fraction/percentage reached of current level, experience needed for current level, experience needed for next level
	getLevelAndFraction : function(exp : integer) : integer, number, integer, integer
	getGrowthFactor : function(townEntity : Engine.Entity, scriptState : TownsGrowthState) : number
end

global record TownGrowthConfig
	expPerCargoItemToTown : integer
	expPerPersonArriveAtTown : integer
	expBaseTownLevel : integer
end

recordDef = false
