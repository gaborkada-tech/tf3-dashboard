recordDef = true

global record HudIconToolbox

	interface HudIconMasterUserParam
		accessNotificationCacheFn : function(Engine.Entity) : {Notification}
		selectedEntity : Engine.Entity

		hideEmptyVehicles : boolean
	end

	record Happiness
		totalWaiting : integer
		unhappy : integer
	end

	record PerkHudIconParam
		path : string
		class : string
	end
	PerkHudIcon : Recipe<PerkHudIconParam>

	HudIconMasterBase : Recipe3<Builtin.HudIconParam, HudIconToolbox.HudIconMasterUserParam, boolean>

	HudIconMasterGame : Recipe2<Builtin.HudIconParam, HudIconToolbox.HudIconMasterUserParam>
end

recordDef = false
