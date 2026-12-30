recordDef = true

global record RombergUtil
	rombergIntegration : function(a : number, h : number, tolerance : number, maxCols : integer, fn : function(number) : number) : { number, number }
end

recordDef = false
