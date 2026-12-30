recordDef = true

global record TransformatorParams
	--
	record TransformatorLanes
		record Curve
			curves : ConstructionUtilSerialized.GeneratedDataGroup.GeneratedCurve
			speed : number
			density : number
			model : string
			tags : string
		end
		lanes : {Curve}
	end

	--
	record ModelParamsHelicopter
		vtol : boolean
	end
		
	--
	record ModelParamsTram
		pantographMin : number
		pantographMax : number
		pantographOffsetFromCenter : number
	end

	--
	record ModelParamsZeppelin
		crewPath : string
		passengerPathsA : {string}
		passengerPathsB : {string}
		passengerPathsC : {string}
	end
	
	--- Dynamic Info that will update every render step
	record DynamicInfo
		world : Transformator.WorldScriptingInfo

		vehicle : Transformator.VehicleScriptingInfo
		roadVehicle : Transformator.RoadVehicleScriptingInfo
		railVehicle : Transformator.RailVehicleScriptingInfo
		tram : Transformator.TramScriptingInfo
		landVehicle : Transformator.LandVehicleScriptingInfo
		aircraft : Transformator.AircraftScriptingInfo
		ship : Transformator.ShipScriptingInfo
		airWaterVehicle : Transformator.AirWaterVehicleScriptingInfo

		industry : Transformator.IndustryScriptingInfo
		station : Transformator.StationScriptingInfo
		townBuilding : Transformator.TownBuildingScriptingInfo

		personCapacity : Transformator.PersonCapacityInfo
		modelPerson : any
		modelPersonIdle : any

		customState : any
	end

	previousInfo : DynamicInfo
	currentInfo : DynamicInfo

	landVehicleApi : Transformator.LandVehicleScriptingApi

	vehicleStaticInfo : Transformator.VehicleStaticScriptingInfo
	aircraftStaticInfo : Transformator.AircraftStaticScriptingInfo

	modelMetadataInfo : Transformator.ModelMetadataInfo

	entityId : Engine.Entity
	instIndex : integer

	transformatorConfigParams : any
end

global record TransformatorUtil
	updateParticleSystemFn : UpdateParticleSystemFn
	getEmittableModelsTownbuildingFn : GetEmittableModelsFn
	computeEmittedModelsTownbuildingFn : ComputeEmittedModelsFn

	getEntityTime : function(gameTime : number, entityId : Engine.Entity) : number

	stableRandomColor : function(entityId : Engine.Entity) : Vec3f

	scaleUserTransfIndicesLoadConfig : function(
		indicesLoadConfig : {integer},
		transfsOutput : Transformator.TransfOutput
	)

	setWheelUserTransf : function(
		modelInfo : Transformator.ModelInfo,
		wheelRotation : number,
		totalDist : number,
		transfsOutput : Transformator.TransfOutput
	)
	addDoorAnimationState : function(
		doorAnimationInfo: Transformator.DoorAnimationInfo,
		transfsOutput : Transformator.TransfOutput
	)
	addBrakeLightsAnimationState : function(
		brakingTimer : number,
		time : number,
		transfsOutput : Transformator.TransfOutput
	)
	addAnimationStatesRailVehicles : function(
		side : {boolean},
		reversed : boolean,
		transfsOutput : Transformator.TransfOutput
	)
	addDriveAnimationState : function(
		totalDist : number,
		reversed : boolean,
		transfsOutput : Transformator.TransfOutput
	)
	addBlinkLightsAnimationState : function(
		turnLeft : boolean,
		turnRight : boolean,
		reversed : boolean,
		leftStationSince : number,
		time : number,
		transfsOutput : Transformator.TransfOutput
	)

	addPantographAnimationState : function(
		landVehicleApi : Transformator.LandVehicleScriptingApi,
		pantographMin : number,
		pantographMax : number,
		pantographOffsetFromCenter : number, -- in vehicle direction
		reversed : boolean,
		distance : number, -- both directions
		transfsOutput : Transformator.TransfOutput
	)

	addDrivingWheelAnimationState : function(
		drivingWheelRadius : number,
		totalDist : number,
		wheelDuration : number,
		reversed : boolean,
		transfsOutput : Transformator.TransfOutput
	)

	addPaddleAnimationState : function(
		paddlePhase : number,
		transfsOutput : Transformator.TransfOutput
	)
	addRudderAnimationState : function(
		rudderAngleZ : number,
		transfsOutput : Transformator.TransfOutput
	)

	addHelicopterAnimationState : function(
		pitchDyn : number,
		velocityX : number,
		touchesGround : boolean,
		bodyAngle : number,
		vtol : boolean,
		transfsOutput : Transformator.TransfOutput
	)
	addPitchAnimationState : function(
		velocity : Vec2f,
		topSpeed : number,
		transfsOutput : Transformator.TransfOutput
	)
	addFlapsAnimation : function(
		flapsDuration : number,
		flaps : number,
		transfsOutput : Transformator.TransfOutput
	)
	addGearAnimation : function(
		gear : boolean,
		gearTime : number,
		gearDuration : number,
		transfsOutput : Transformator.TransfOutput
	)
	addAircraftControlSurfacesAnimation : function(
		aileronLeft : number,
		elevator : number,
		roll : number,
		transfsOutput : Transformator.TransfOutput
	)
	addAircraftLightsAnimation : function(
		gear : boolean,
		gearTime : number,
		gameTime : number,
		time : number,
		transfsOutput : Transformator.TransfOutput
	)
	addBlurredPropsAnimation : function(
		propPhase : number,
		hasPropsBlurred : boolean,
		thrust : number,
		maxThrust : number,
		transfsOutput : Transformator.TransfOutput
	)
	addAircraftWheelTransformation : function(
		modelInfo : Transformator.ModelInfo,
		touchesGround : boolean,
		totalDist : number,
		wheelAngleZ : number,
		transfsOutput : Transformator.TransfOutput
	)

	calculateTilt : function(
		landVehicleApi : Transformator.LandVehicleScriptingApi,
		speed : number,
		distance : number, -- both directions
		trainReversed : boolean
	) : number

	--- Attribute position for color instance attribute
	colorAttributePostition : integer
	--- Attribute position for age instance attribute
	ageAttributePostition : integer
	--- Attribute position for the first color of cblend 4 instance attribute
	color0AttributePostition : integer
	--- Attribute position for the seconn color of cblend 4 instance attribute
	color1AttributePostition : integer
	--- Attribute position for the third color of cblend 4 instance attribute
	color2AttributePostition : integer
	--- Attribute position for the fourth color of cblend 4 instance attribute
	color3AttributePostition : integer
end

global type UpdateFn = function(
	captureParams : any,
	transformatorParams : TransformatorParams,
	transfsOutput : Transformator.TransfOutput
)
global type UpdateParticleSystemFn = function(
	captureParams : any,
	transformatorParams : TransformatorParams,
	Transformator.ParticleSystem
)
global type GetEmittableModelsFn = function(
	captureParams : any,
	transformatorParams : TransformatorParams
) : {string}
global type ComputeEmittedModelsFn = function(
	captureParams : any,
	transformatorParams : TransformatorParams,
	modelEmitter : Transformator.ModelEmitter
)

recordDef = false
