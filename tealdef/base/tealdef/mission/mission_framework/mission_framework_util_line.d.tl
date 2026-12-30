recordDef = true

global record MissionFrameworkUtilLine
	getAllLinesBetweenStations : function(from : MissionInterface.PosRadius, to : MissionInterface.PosRadius) : {Engine.Entity}
	getAnyLineBetweenZones : function(from : MissionInterface.PosRadius, to : MissionInterface.PosRadius) : Engine.Entity
end

recordDef = false
