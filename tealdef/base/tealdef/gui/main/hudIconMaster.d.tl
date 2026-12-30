recordDef = true

global record HudIconMaster
	record Happiness
		totalWaiting : integer
		unhappy : integer
	end

	interface HudIconMasterUserParam
		accessNotificationCacheFn : function(Engine.Entity) : {Notification}
		selectedEntity : Engine.Entity
	end
end

recordDef = false
