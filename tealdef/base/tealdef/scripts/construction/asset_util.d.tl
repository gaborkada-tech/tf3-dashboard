recordDef = true

global record AssetUtil
	record ModelList is {string} end -- paths pointing to .mdl files

	--- Map of asset group names to list of model file paths
	assets : {string : ModelList}
end

recordDef = false
