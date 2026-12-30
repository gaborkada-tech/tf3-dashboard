recordDef = true

global record LangUtil
	format : function(string, { string : string }) : string
	formatInt : function(integer) : string
	formatPlainInt : function(integer) : string
	formatNumber : function(value : number, decimals : integer) : string

	stringContains : function(string, string) : boolean
	compareStrings : function(string, string) : integer

	formatPercentageBoost : function(value : number) : string
end

recordDef = false
