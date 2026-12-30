recordDef = true

global record GResColor is {number} end -- {number} is expected to have length 3 or 4
global record GResColorRange
	min : GResColor
	max : GResColor
end
global record GResColorArray is {GResColor} end

global record GResTransparency
	metamethod __index : function(GResTransparency, string) : number

	VeryLow : number
	Low : number
	Medium : number
	High : number
	VeryHigh : number
end

global record ColorUtil
	toVec3 : function(color : GResColor) : Vec3f
	toVec4 : function(color : GResColor) : Vec4f

	toRange3 : function(colorRange : GResColorRange) : {Vec3f, Vec3f} -- {min, max}
	toRange4 : function(colorRange : GResColorRange) : {Vec4f, Vec4f} -- {min, max}

	toArray3 : function(colorArray : GResColorArray) : {Vec3f}
	toArray4 : function(colorArray : GResColorArray) : {Vec4f}
	toArray4WithTransparency : function(colorArray : GResColorArray, alpha : number) : {Vec4f}

	withTransparency : function(gResColor : GResColor, alpha : number) : Vec4f
	withTransparencyRaw : function(gResColor : GResColor, alpha : number) : GResColor

	mixColors : function(colorA : GResColor, colorB : GResColor, amount : number) : Vec4f
	mixColorsRaw : function(colorA : GResColor, colorB : GResColor, amount : number) : GResColor

	getHoverFrom : function(enabledColor : GResColor) : Vec4f
	getHoverFromRaw : function(enabledColor : GResColor) : GResColor

	getActiveFrom : function(enabledColor : GResColor) : Vec4f
	getActiveFromRaw : function(enabledColor : GResColor) : GResColor
end

recordDef = false
