recordDef = true

global type VecCol = {number, number, number, number}
global type MatCols = {VecCol, VecCol, VecCol, VecCol}

global record RocketParams 
	thrust : number
	mass : number
	gravity : Vec3f
	timeOnGround : number
	animationStartDelay : number
	totalFlightTime : number
	finalPitchAngle : number
	verticalPhaseTime : number
	maxAltitude : number
	rotZ : number
end

global record RocketUtil
	record RocketData
		rocketEntity : EntityUtil.EntityAndRevision
		initialTransf : MatCols
		velocity : {number}
		position : {number}
		flightTime : number
		spawnTime : number
		atMaxAltitude : boolean
		rotZ : number
		color : {number, number, number}
		size : number
	end

	spawnNew : function(model : string, transf : MatCols, rocketParams : RocketParams, callback : function(RocketData))
	update : function(rocketData : RocketData, dt : number, rocketParams : RocketParams) : boolean
end

global record RocketState
	rockets : {RocketUtil.RocketData}
	spawnTime : integer
end

recordDef = false
