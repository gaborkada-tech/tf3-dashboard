recordDef = true

global enum GameTimeStateMode 
	"Constant"
	"Automatic"
	"Local"
	"Dynamic"
end

global enum WeatherStateMode 
	"Constant"
	"Dynamic"
end

global record GameTimeState
	version : integer

	timeOfDayMode : GameTimeStateMode
	currentTimeOfDayState : integer
	timeOfDayTarget : integer
	timeOfDayTargetSpeed : number
	nextTimeOfDayChange : integer

	weatherMode : WeatherStateMode
	currentWeatherState : integer
	cloudCoverageTarget : number
	cloudCoverageTargetSpeed : number
	nextChange : integer
end

global record GameTimeConfig
	timeOfDayMode : GameTimeStateMode
end

global record WeatherConfig
	weatherMode : WeatherStateMode
end

global record GameTimeGUIState

end

global record SetModeCommand
	mode : GameTimeStateMode
end

global record SetWeatherModeCommand
	weatherMode : WeatherStateMode
end

recordDef = false
