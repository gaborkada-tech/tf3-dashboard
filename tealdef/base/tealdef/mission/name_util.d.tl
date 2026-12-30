recordDef = true

global record NameUtil
	setName : function(id : Engine.Entity, name : string, tagged : {Engine.Entity : boolean}, missionInitRedundancyChecks? : boolean)
	checkTagged : function(tagged : {Engine.Entity : boolean}, printParams? : boolean)
end

recordDef = false
