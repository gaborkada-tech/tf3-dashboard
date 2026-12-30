recordDef = true

global record MoreCapacityMetadata
	passenger: integer
end

global record StationMetadata
	moreCapacity : MetadataAccessor<ConstructionDescMetadata, MoreCapacityMetadata>
	comfortFactor : MetadataAccessor<ConstructionDescMetadata, number>
end

recordDef = false
