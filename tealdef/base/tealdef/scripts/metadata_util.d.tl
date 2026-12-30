recordDef = true

global record MetadataAccessor<C, T>
	set : function(container : C, value : T)
	get : function(container : C) : T

	-- creates a function that will insert into the container
	make : function(value : T) : function(C)
end

global type ConstructionDescMetadata
global type ConstructionInstanceMetadata
global type SubconstructionInstanceMetadata
global type SavegameScriptMetadata

global record MetadataUtil
	record MetadataTypeUtil<C>
		register : function<T>(key : string) : MetadataAccessor<C, T>
		make : function(uses : {function(C)}) : C
	end

	constructionDesc : MetadataTypeUtil<ConstructionDescMetadata>
	constructionInstance : MetadataTypeUtil<ConstructionInstanceMetadata>
	subconstructionInstance : MetadataTypeUtil<SubconstructionInstanceMetadata>
	savegameScript : MetadataTypeUtil<SavegameScriptMetadata>
end

recordDef = false
