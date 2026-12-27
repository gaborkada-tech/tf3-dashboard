recordDef = true

global record VehicleUtil
	record AgeInfo
		age : string
		purchaseTime : integer
		agePercent : number
		timeRemaining : string | nil
	end

	makePart : function(modelId : integer, forward : boolean, color : Vec3f) : TransportVehiclePart
	getLifespan : function(integer) : integer
	getMinPurchaseTimeAndLifespan : function(Engine.Component.TransportVehicle) : {integer, integer}
	getDepotCarriers : function(Engine.Entity) : {Carrier}
	getDepotCarrier : function(Engine.Entity) : Carrier
	getDepotTransportModes : function(Engine.Entity) : {TransportMode : boolean}

	enum VehicleType
		"Train"
		"Tram"
		"Bus"
		"Truck"
		"Ship"
		"Airplane"
		"Helicopter"
	end

	getVehicleTypeFromModel : function(model : Model) : VehicleType
	getVehicleTypeFromEntity : function(ent : Engine.Entity) : VehicleType

	ConditionLevels : {string}
	getConditionText : function(number) : string
	getConditionIcon : function(number) : string

	MaintenanceLevels : {string}

	getNoise01 : function(emissions : number, carrier : Carrier) : number
	getPollution01 : function(emissions : number, carrier : Carrier) : number

	isAbleToLoadCargo : function(tv : Engine.Component.TransportVehicle) : boolean
	isAbleToLoadPassenger : function(tv : Engine.Component.TransportVehicle) : boolean

	record Ranges
		year : integer
		onlyPassengers : boolean | nil
		minSpeed : number
		maxSpeed : number
		maxPower : number
		maxThrust : number
		maxRunningCosts : number
		pollutionScoreRange : {number, number}
		noiseScoreRange : {number, number}
		comfortScoreRange : {number, number}
		loadSpeedScoreRange : {number, number}
	end

	getRanges : function(carrier : Carrier, onlyPassengers : boolean, year : integer) : Ranges

	getAvgMaintenanceState : function(Engine.Entity) : number, number

	record Emissions
		score : integer
		currentBase : integer
		currentExtra : integer
		conditionIndex : integer
	end

	getAge : function(Engine.Entity) : AgeInfo

	GetVehicleModelIds : function(Engine.Entity) : {integer}

	getPowerRatingTextAndToolTip : function(weight : number, power : number, 
		tractiveEffort : number, topSpeed : number, rollingFriction : number) : {string, string, number}
		
	isCurrentlyAbleToHoldPassengers : function(vehicleEntity : Engine.Entity) : boolean
end

recordDef = false
