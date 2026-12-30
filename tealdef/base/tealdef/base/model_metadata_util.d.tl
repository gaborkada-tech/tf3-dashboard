recordDef = true

global record ModelMetadataUtil
	convertEmissionData : function(fileName : string, data : table) : table
	addEmissionMetadata : function(fileName : string, data : table) : table

	addCostMetadata : function(fileName : string, data : table) : table

	addTransportVehicleTransportModes : function(fileName : string, data : table) : table
	addFilterTags : function(fileName : string, data : table) : table
	newLoadSpeedsAndMaintenanceFactor : function(fileName : string, data : table) : table
	turnRoadAndRailToLandVehicle : function(fileName : string, data : table) : table
	addVehicleExtent : function(fileName : string, data : table) : table
	addTransformatorConfig : function(fileName : string, data : table) : table
	toCompartmentList : function(fileName : string, data : table) : table
	replaceMeshIdWithNodeName : function(fileName : string, data : table) : table
	squeezeConfigsToOneConfigForVehicles : function(fileName : string, data : table) : table
	sortLods : function(fileName : string, data : table) : table
	addTextureLods : function(fileName : string, data : table) : table
	addTreeReputationFactor : function(fileName : string, data : table) : table

	makeLoadIndicators : function(fileName : string, data : table) : table
	makeLoadIndicatorFormats : function(fileName : string, data : table) : table

	makeCargoEntry : function(fileName : string, data : table) : table
	makeCargoTypeSet : function(fileName : string, data : table) : table
	convertCargoType : function(oldCargoType : string, debugContext : string) : string
	convertCargoTypeSet : function(oldCargoTypeSet : table, debugContext : string) : table
	convertCargoTypes : function(fileName : string, data : table) : table
	addIconMetadata : function(fileName : string, data : table) : table

	convertParticleSystem : function(fileName : string, data : table) : table
end

recordDef = false
