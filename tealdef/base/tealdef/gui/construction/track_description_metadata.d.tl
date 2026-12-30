recordDef = true

global record TrackDescriptionMetadata
	record TrackDetails
		speed : number
		numLanes : integer
	end
	constructionDesc : MetadataAccessor<ConstructionDescMetadata, TrackDetails>
end

recordDef = false
