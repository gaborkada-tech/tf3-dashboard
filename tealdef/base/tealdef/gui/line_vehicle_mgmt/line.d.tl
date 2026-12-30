recordDef = true

global record Line
	record PassThroughStopData
		minWaitingTime : number
		maxWaitingTime : number
		maxAdditionalWaitingTime : number
		stopConfig : Engine.Component.Line.StopConfig
		loadMode : Engine.Component.Line.LoadMode
	end

	record ReactTerminal
		stationGroup : Engine.Entity
		station1 : integer -- 1-based index in stationGroup
		terminal1 : integer -- 1-based index in station
		alternativeTerminals : {StationTerminal}
		loadMode : Engine.Component.Line.LoadMode

		passThroughStopData : PassThroughStopData -- not used by line editor, but need to store them so we can create the updateline command
	end


	record ReactVia
		waypoint : Waypoint -- nil if not a waypoint
		stop : ReactTerminal
	end

	record ReactLine
		entityAndRevision : EntityUtil.EntityAndRevision
		path : {ReactVia}
		customFilters : boolean
		reservationPriority : number
		maxWaypointTag : integer

		color : Vec3f
		
		carrierFilter : {Carrier : boolean}
	end

	record DnDLineStop
		lineEntity : Engine.Entity
		lineRevision : Engine.Revision
		stopNumber : integer
		apiStopIndex0 : integer
	end
end

recordDef = false
