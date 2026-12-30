recordDef = true

global record TutorialStoryUtil
	TownDistrictRadius : number
	getCapital : function() : Engine.Entity
	getCapitalName : function() : string
	getSecondTown: function() : Engine.Entity
	getSecondTownName: function() : string
	getPositionSafe : function(entity : Engine.Entity) : Vec3f
	getTownDistrictCenterSafe : function(town : Engine.Entity, landUseType : LandUseType) : Vec3f
	getCapitalCargoDemand : function(cargoTypeRes : string) : number
	getStoredEntity : function(taskKey : string) : Engine.Entity
	toPosRadius : function(pos : Vec3f, radius : number) : MissionInterface.PosRadius
	getBaseEdgesInDistrictType : function(landUseType : LandUseType) : {Engine.Entity}
	makeStopConfig : function(edges : {Engine.Entity}) : BuildConstructionUtil.ProposalHandlerConfig
	getDepotPosition : function() : {number, number, number}
	getAllBusTypes : function() : {string : integer}
	getAllTrucksWithClasses : function(allowedClasses : {string}) : {string : integer}
	makeDisabledListExcept : function(exceptions? : {string}) : {string}
	getClosestIndustryToTown : function(conName : ResName, townEntity : Engine.Entity) : Engine.Entity
	getIndustryToConnect : function() : Engine.Entity
	calcAnnualShipmentSafe : function(industryEntity : Engine.Entity) : integer
	makeAreaForIndustry : function(entity : Engine.Entity, radius : number) : MissionInterface.PosRadius
	makeAreaForIndustryRoadSegment : function(entity : Engine.Entity) : MissionInterface.PosRadius
	constructPolygonForWaterIndustry : function(entity : Engine.Entity) : PolygonUtil.Polygon
	hasAnySingleVehicleSupplyLine : function(pos1 : {MissionInterface.PosRadius}, pos2 : {MissionInterface.PosRadius}, cargoTypeRes : string) : boolean
end

recordDef = false
