recordDef = true

global record ManagerTooltipsUtil
	record SendToLineOrDepotParams
		numVehicles : integer
		lineOrDepotEntity : Engine.Entity
	end

	Debug : Recipe<string>

	Default : Recipe<any>
	makeSelectLineTooltip : function(entity : Engine.Entity) : string
	SelectLine : Recipe<LineUtil.LineSelectionDetails>
	makeAddVehicleToSelectionTooltip : function(Engine.Entity) : string
	AddVehicleToSelection : Recipe<Engine.Entity>
	makeRemoveVehicleFromSelectionTooltip : function(Engine.Entity) : string
	RemoveVehicleFromSelection : Recipe<Engine.Entity>
	makeAddVehicleToListTooltip : function(Engine.Entity) : string
	AddVehicleToList : Recipe<Engine.Entity>
	RemoveVehicleFromList : Recipe<Engine.Entity>
	OpenDepot : Recipe<Engine.Entity>
	AddOrRemoveDepotVehiclesToVehicleList : Recipe<LineUtil.VehicleDepotDetails>
	OpenWarehouse : Recipe<Engine.Entity>
	CreateLine : Recipe<LineUtil.StationSelectionDetails>
	CreateLineError : Recipe<any>

	LMDefault : Recipe<any>
	LMDefaultMoveStop : Recipe<any>
	LMDefaultMoveWaypoint : Recipe<any>
	LMSelectSection : Recipe<integer>
	LMSelectSectionFirst : Recipe<any>
	LMMoveStopTarget : Recipe<LineUtil.StationSelectionDetails>
	LMMoveStopTargetError : Recipe<any>
	LMMoveWaypoint : Recipe<LineUtil.WaypointSelectionDetails>
	LMSelectDepotForLine : Recipe<LineUtil.DepotAndLineParams>
	LMMoveWaypointTarget : Recipe<Waypoint>
	LMWaypointTooClose : Recipe<Waypoint>
	LMWaterWaypointOnLand : Recipe<Waypoint>
	LMAddStop : Recipe<LineUtil.StationSelectionDetails>
	LMAddWaypoint : Recipe<Waypoint>
	LMPromptWaypointModifier : Recipe<Waypoint>

	VMDefault : Recipe<integer>
	VMSendToLine : Recipe<SendToLineOrDepotParams>
	VMSendToNewLine : Recipe<integer>
	VMSendToDepot : Recipe<SendToLineOrDepotParams>
end

recordDef = false
