recordDef = true

global record EmissionSimState
	ecoLevels : {Engine.Entity : { EntityUtil.EntityAndRevision, integer }}
	version : integer
end

global record EmissionLegacyUtil
	currentVersion : integer
	updateLegacyState : function(townsState : EmissionSimState)
end

recordDef = false
