recordDef = true

global record GraphicsPresetsUtil
	getGraphicPreset : function(presets : {{string : {any, any}}}, config : AppConfig) : integer
	setGraphicPreset : function(presets : {{string : {any, any}}}, config : AppConfig, option : integer, inGame : boolean)

	getDesktopPresets : function() : {{string : {any, any}}}
	getConsolePresets : function() : {{string : {any, any}}}

	getInitialGraphicsPresetDesktop : function(param : GraphicsPresetParam, appConfig : AppConfig)
	getInitialGraphicsPresetConsole : function(appConfig : AppConfig)
end

recordDef = false
