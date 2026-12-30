recordDef = true

global record GameBar
	record RadialMenuApi
		show : function()
	end
	record GameBarParam
		record Setup
			record Money
				show : boolean
				editable : boolean
			end
			money : Money
			hasCompany : boolean

			hasMapGeneratorNodeEditor : boolean
			hasHeightMapGenerator : boolean
			hasHeightMapImporter : boolean
			hasHeightMapExporter : boolean
			hasHeightMapTextureTool : boolean
			hasTownGenerator : boolean
			hasIndustryGenerator : boolean
			hasTownIndustryImporter : boolean
			hasTownIndustryExporter : boolean
			hasStreetMapGenerator : boolean
			mapEditorGlobalStateRef : ReactRefT<MapEditor.GlobalState>
			
			hasTownBuilder : boolean
			hasIndustryBuilder : boolean
			
			hasPerksMenu : boolean
			hasLineVehicleManager : boolean
			hasInfrastructures : boolean
			hasTracksMenu : boolean

			statisticsEnabled : {StatisticsRecipeParams.TabKey : boolean}

			dateEditable : boolean
			environmentEditable : boolean

			isWelcomeScreenEnabled : boolean
		end
		setup : Setup

		radialMenuRef : ReactRefWrapApiT<Builtin.RadialMenuParam, RadialMenuApi>
		gameCtx : GameContext
		gameSpeedHelper : ReactRefWrapApi0<GameSpeedApi>
		gameUiProxyRootRef : ReactRefWrap
		activateInspector : function()
		deactivateInspector : function()
	end
	GameBar : Recipe<GameBarParam>

	record MainRadialMenuParam
		gameCtx : GameContext
		modAreaEnabled : boolean
		statisticsEnabled : {StatisticsRecipeParams.TabKey : boolean}
		dateEditable : boolean
		environmentEditable : boolean
	end
	MainRadialMenu : Recipe<MainRadialMenuParam>
end

recordDef = false
