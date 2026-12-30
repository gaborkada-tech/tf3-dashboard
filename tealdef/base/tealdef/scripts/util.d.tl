

global record Util
	-- teal only extension of util --> call with util.funYouWannaCall(...) and util = ug_require "path/to/this"
	useFn : function(string) : function
	formatTimePoint : function (number) : string

	enum DurationRounding
		"OnlyMonth"
		"Month"
		"Year"
	end
	formatDurationWithCurrentCalenderSpeed : function(durationInDefaultSpeedMs : integer, integer, ?DurationRounding) : string
end
