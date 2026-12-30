recordDef = true

global record ParticleReactUtil
	--- Simplified proxy for creating particle emitters 
	--- See Builtin.Type.ParticleSystem2dEmitter for details on the parameters
	record Emitter
		emissionEnabled : boolean
		speed : number
		
		texture : string

		--- number|ParticleParamFloat.RandomMinMax|ParticleParamFloat.ComponentWiseMinMax
		duration : number|any
		--- number|ParticleParamFloat.RandomMinMax|ParticleParamFloat.ComponentWiseMinMax
		emissionInterval : number|any
		--- number|ParticleParamFloat.RandomMinMax|ParticleParamFloat.ComponentWiseMinMax
		burstCount : number|any
		--- number|ParticleParamFloat.RandomMinMax|ParticleParamFloat.ComponentWiseMinMax
		burstInterval : number|any
		--- number|ParticleParamFloat.RandomMinMax|ParticleParamFloat.ComponentWiseMinMax
		lifeTime : number|any
		subEmitters : {Builtin.Type.ParticleSystem2dSubEmitter}

		shape : Builtin.Type.ParticleSystem2dEmitterShape

		--- Vec2f|ParticleParamVec2f.RandomMinMax|ParticleParamVec2f.ComponentWiseMinMax
		velocity : Vec2f|any
		--- number|ParticleParamFloat.RandomMinMax|ParticleParamFloat.ComponentWiseMinMax
		velocityByDirection : number|any
		velocityOverLifeTime : {ParticleParamCurveVec2f.CurvePoint}
		--- Vec2f|ParticleParamVec2f.RandomMinMax|ParticleParamVec2f.ComponentWiseMinMax
		gravity : Vec2f|any

		orientation : Vec2f

		--- number|ParticleParamFloat.RandomMinMax|ParticleParamFloat.ComponentWiseMinMax
		rotationByDirection : number|any
		--- number|ParticleParamFloat.RandomMinMax|ParticleParamFloat.ComponentWiseMinMax
		rotation : number|any
		--- number|ParticleParamFloat.RandomMinMax|ParticleParamFloat.ComponentWiseMinMax
		rotationSpeed : number|any
		--- number|ParticleParamFloat.RandomMinMax|ParticleParamFloat.ComponentWiseMinMax
		rotationSpeedByDirection : number|any
		colorOverLifeTime : {ParticleParamCurveVec3f.CurvePoint}
		alphaOverLifeTime : {ParticleParamCurveFloat.CurvePoint} 
		--- Vec2f|ParticleParamVec2f.RandomMinMax|ParticleParamVec2f.ComponentWiseMinMax
		size : Vec2f|any
		scaleOverLifeTime : {ParticleParamCurveVec2f.CurvePoint}
	end
	
	makeCompanyLevelUpParticles : function(overrides? : Emitter) : {Builtin.Type.ParticleSystem2dEmitter}
	
	makeUnlockAnimationParticles : function(overrides1? : Emitter, overrides2? : Emitter) : {Builtin.Type.ParticleSystem2dEmitter}

	makeParticleSystem2dEmitter : function(...: Emitter) : Builtin.Type.ParticleSystem2dEmitter
end

recordDef = false
