recordDef = true

global record UfoUtil
	enum UfoState
		"Approach"
		"Target"
		"Abduct"
		"Leave"
		"Despawn"
	end

	record UfoData
		ufoEntity : EntityUtil.EntityAndRevision
		cowEntity : EntityUtil.EntityAndRevision
		state : UfoState
		velocity : {number}
		target : {number}
		abductSpeed : number
	end

	spawnNew : function(callback:function(UfoData)) : boolean
	update : function(data : UfoData, dt : number) : boolean
end

recordDef = false
