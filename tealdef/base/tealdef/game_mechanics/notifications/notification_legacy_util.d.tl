recordDef = true

global record NotificationLegacyUtil
	CurrentVersion : integer
	makeInitialState : function() : NotificationsState
	updateLegacyState : function(notificationsState : NotificationsState)
end

recordDef = false
