recordDef = true

global record NotificationReactUtil
	record HudIconsParam
		accessNotificationCacheFn : function(Engine.Entity) : {Notification}
		entity : Engine.Entity
	end
	NotificationHudIcons : Recipe<HudIconsParam>

	record NotificationSimpleIconParam
		icon : string
		status : NotificationGuiData.Status -- optional
		type : NotificationGuiData.Type
	end
	NotificationSimpleIcon : Recipe<NotificationSimpleIconParam>

	record NotificationProgressIconParam
		icon : string
		status : NotificationGuiData.Status -- optional
		type : NotificationGuiData.Type
		percentage : number
	end
	NotificationProgressIcon : Recipe<NotificationProgressIconParam>

	record NotificationProgressData
		description : string
		icon : string
		status : NotificationGuiData.Status -- optional
		type : NotificationGuiData.Type

		progress : NotificationGuiData.Progress -- optional
		progresses : {NotificationGuiData.Progress}
	end
	NotificationProgressContent : Recipe<NotificationProgressData>
end

recordDef = false
