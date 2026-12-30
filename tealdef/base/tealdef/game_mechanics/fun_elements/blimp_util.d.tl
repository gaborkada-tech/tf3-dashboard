recordDef = true

global record BlimpUtil
	enum BlimpState
		"Approaching"
		"Circling"
		"Leaving"
		"Despawn"
	end

	enum Era
		"EraA"
		"EraB"
		"EraC"
	end

	record BlimpData
		blimpEntity : EntityUtil.EntityAndRevision
		townEntity : EntityUtil.EntityAndRevision
		era : Era
		state : BlimpState
		velocity : {number}
		velocityNormalized : number
		velocityMin : number
		velocityMax : number
		roll : number
		elevator : number
		flyHeight : number
		flyRadius : number
		target : {number}
		targetSetTime : number
	end

	spawnNew : function(townEntity : Engine.Entity, callback:function(BlimpData))
	update : function(blimpData : BlimpData, dt : number) : boolean
end

recordDef = false
