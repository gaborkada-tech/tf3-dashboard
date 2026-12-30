recordDef = true

global record EntityWindowHud
	interface EntityWindowHudUserParam is HudIconToolbox.HudIconMasterUserParam
		cargoTypes : {CargoTypeId : CargoUtil.StockProperties}
	end

	filterIndustryHudActionTooltip : function(entity : Engine.Entity, userParam : EntityWindowHudUserParam) : boolean
	getIndustryHudIconPreFilter : function() : {Engine.ComponentType}
	IndustryHudIconMaster : Recipe2<Builtin.HudIconParam, EntityWindowHudUserParam>

	filterPerkHudActionTooltip : function(entity : Engine.Entity, userParam : EntityWindowHudUserParam) : boolean
	getPerkHudIconPreFilter : function() : {Engine.ComponentType}
	PerkHudIconMaster : Recipe2<Builtin.HudIconParam, EntityWindowHudUserParam>

	getLineHudIconPreFilter : function() : {Engine.ComponentType}
	LineHudIconMaster : Recipe2<Builtin.HudIconParam, EntityWindowHudUserParam>

	record SubventionHudUserParam
		subvention : ISubvention
	end
	getSubventionHudIconPreFilter : function() : {Engine.ComponentType}
	SubventionHudIconMaster : Recipe2<Builtin.HudIconParam, SubventionHudUserParam>

	filterTownBuildingHudActionTooltip : function(entity : Engine.Entity, userParam : EntityWindowHudUserParam) : boolean
	getTownBuildingHudIconPreFilter : function() : {Engine.ComponentType}
	TownBuildingHudIconMaster : Recipe2<Builtin.HudIconParam, EntityWindowHudUserParam>

	getStationGroupHudIconPreFilter : function() : {Engine.ComponentType}
	StationGroupHudIconMaster : Recipe2<Builtin.HudIconParam, EntityWindowHudUserParam>

	record TownHudUserParam is EntityWindowHudUserParam
		currentTab : TownReactUtil.TownInfoTabType
		showAllTowns : boolean
	end
	filterTownHudActionTooltip : function(entity : Engine.Entity, userParam : TownHudUserParam) : boolean
	getTownHudIconPreFilter :  function(currentTab : TownReactUtil.TownInfoTabType) : {Engine.ComponentType}
	TownHudIconMaster : Recipe2<Builtin.HudIconParam, TownHudUserParam>

	record MaintenanceHudUserParam is HudIconToolbox.HudIconMasterUserParam
		transportModes : {TransportMode}
	end
	MaintenanceHudIconMaster : Recipe2<Builtin.HudIconParam, MaintenanceHudUserParam>
	getMaintenanceHudIconPreFilter : function() : {Engine.ComponentType}

	record VehicleHudUserParam is HudIconToolbox.HudIconMasterUserParam
		lineEntity : Engine.Entity
	end
	VehicleHudIconMaster : Recipe2<Builtin.HudIconParam, VehicleHudUserParam>
	getVehicleHudIconPreFilter : function() : {Engine.ComponentType}
end

recordDef = false
