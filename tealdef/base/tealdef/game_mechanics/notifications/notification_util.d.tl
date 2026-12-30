recordDef = true

global record NotificationUtil
	defaultAutoDismissDurationMs : integer

	getGuiTypeFromNotificationType : function(name : string) : NotificationGuiData.Type
	getInitiallyIgnoredTypes : function() : {string : boolean}
	getNotificationType2Label : function() : {string:string}
	getAllNotificationGuiTypes : function() : {NotificationGuiData.Type}
	getAllNotificationTypesForGuiType : function(guiType : NotificationGuiData.Type) : {string}
	getNotificationSimUpdateScript : function(type : string) : string

	removeNotification : function(NotificationsState, integer)
	addNotification : function(NotificationsState, Notification) : integer
	enlistNotification : function(state : NotificationsState, notificationId : integer)
	dismissNotification : function(state : NotificationsState, notificationId : integer)
	updatePersistentNotifications : function(NotificationsState, {string : {integer}}, PersistentNotifications)
	removePersistentNotifications : function(NotificationsState, {string : {integer}}, RemovePersistentNotifications)
	externalGetNotificationsState : function() : NotificationsState
	getPersistentHistoryByType : function(state : NotificationsState) : {string : {integer}}
	removeUnavailableAvailabilityNotifications : function(state : NotificationsState)

	externalGetNotificationsStateNative : function() : NativeLuaTable
	getPersistingEntity2NotificationFromNative : function(nativeState : NativeLuaTable) : {Engine.Entity : {integer}}
	getHistoryFromNative : function(nativeState : NativeLuaTable) : {integer}
	getNotificationFromNative : function(nativeState : NativeLuaTable, notificationId : integer) : Notification
	getNotificationEntryFromNative : function(nativeState : NativeLuaTable, notificationId : integer) : NotificationsState.Entry

	makeDefaultWouldClick : function(entityAndRevision : {EntityUtil.EntityAndRevision}) : function() : boolean
	makeDefaultOnClick : function(entityAndRevision : {EntityUtil.EntityAndRevision}) : function(stack : boolean) : boolean
end

recordDef = false
