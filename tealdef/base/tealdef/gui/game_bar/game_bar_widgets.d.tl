recordDef = true

global record GameBarWidgets
	record GameSpeedControlParams
		gameSpeedHelper : ReactRefWrapApi0<GameSpeedApi>
		gameUiProxyRootRef : ReactRefWrap
		gameCtx : GameContext
	end
	GameSpeedControl : Recipe<GameSpeedControlParams>

	record DateState
		year : integer
		month : integer
		day : integer
	end
	CalendarDisplay : Recipe<DateState>
	makeDateState : function() : DateState

	record CalendarEditorToolParams is ToolReactUtil.IToolParam
		dateEditable : boolean
		environmentEditable : boolean
	end
	CalendarEditorTool : ReactToolDefinition<CalendarEditorToolParams>

	AdvancedCameraControl : Recipe0
	FreeCameraTool : Recipe<GameContext>
	MusicPlayerControl : Recipe<GameContext>

	GameBarInfoDisplay : Recipe0
	GameBarInfoDisplayExtension : ExtensionPoint0
end

recordDef = false
