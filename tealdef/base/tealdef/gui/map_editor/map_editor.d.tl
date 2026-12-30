recordDef = true

global record MapEditor

	enum MapEditorToolVariant
		"map-editor-generate-heightmap"
		"map-editor-import-heightmap"
		"map-editor-generate-townsIndustries"
		"map-editor-generate-street"
	end
	record MapEditorConfig
		mapEditorGlobalStateRef : ReactRefT<MapEditor.GlobalState>

		hasHeightMapImporter : boolean
		hasHeightMapExporter : boolean
		
		hasTownGenerator : boolean
		hasIndustryGenerator : boolean
		hasTownIndustryImporter : boolean
		hasTownIndustryExporter : boolean
	end

	record GlobalState
		operationInProgress : string
	end

	record MapEditorToolParams is ToolReactUtil.IToolParam
		variant : MapEditorToolVariant
		mapEditorGlobalStateRef : ReactRefT<MapEditor.GlobalState>
		
		hasHeightMapImporter : boolean
		hasHeightMapExporter : boolean
		
		hasTownGenerator : boolean
		hasIndustryGenerator : boolean
		hasTownIndustryImporter : boolean
		hasTownIndustryExporter : boolean
	end

	MapEditorTool : ReactToolDefinition<MapEditor.MapEditorToolParams>

	-- for performance reasons, the windows are created initially and reused later
	prepareWindows : function(gameCtx : GameContext, MapEditor.MapEditorConfig)
end

recordDef = false
