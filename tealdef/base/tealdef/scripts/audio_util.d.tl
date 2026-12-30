recordDef = true

global record AudioUtil
	plotSqrtY : function(refSpeed : number, y0 : number, y1 : number) : { number, number }
	plotSqrt : function(x0 : number, y0 : number, x1 : number, y1 : number, num : number) : { number, number }
	sampleCurve : function(nodes : { {number, number} }, x : number) : number
end

recordDef = false
