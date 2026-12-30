recordDef = true

global type RiverId = integer

global record MapBounds 
	min : Vec2Serialized.Vec2
	max : Vec2Serialized.Vec2
end

global record RiverStartConfig 
	getStartWeight : function(Vec2Serialized.Vec2) : number

end

global record RiverStartResult
	pos : Vec2Serialized.Vec2
	angle : number
	weight : number
end

global record RiverData
	riverId : integer
	position : Vec2Serialized.Vec2
end

global record RiverMap
	riverMap : {{RiverData}}
end

global record RiverBuilderConfig 
	curvature : number
	map : RiverMap
	getRiverWeight : function(Vec2Serialized.Vec2) : number
	depthScale : number
	segmentLength : number
	minLength : number
	bounds : MapBounds
	maxOrder : integer
	baseProbability : number
	minDist : number
	currentRiverId : RiverId
end

global record RiverResult
	record Feature
		curve : boolean
		lake : boolean
		lakeDist : number
	end
	points : {Vec2Serialized.Vec2}
	widths : {Vec2Serialized.Vec2}
	depths : {number}
	tangents : {Vec2Serialized.Vec2}
	widthTangents : {Vec2Serialized.Vec2}
	depthTangents : {number}
	features : {Feature}
	feeders : {integer}
end

global record RidgeResult
	points : {Vec2Serialized.Vec2}
	heights : {number}
	directions : {number}
end

global record RidgesBuilderConfig
	bounds : MapBounds
	density : number
	minHeight : number
	maxHeight : number
	probabilityLow : number
	probabilityHigh : number
	ridgeMask : function(Vec2f) : number
end

global record RidgesResult
	points : {{number, number}}
	heights : {number}
	directions : {number}
end

global record SubdivideConfig
	nSegments : integer
end

global record LakeConfig
	probability : function(Vec2Serialized.Vec2) : number
	startProbability : function(Vec2Serialized.Vec2) : number
	endProbability : function(number, Vec2Serialized.Vec2) : number
	makeProfile : function(number) : Vec2Serialized.Vec2, number
end

global record RidgesConfig
	bounds : MapBounds
	probabilityLow : number
	probabilityHigh : number
	minHeight : number
	maxHeight : number
	ridgeMask : function(pos : Vec2f) : number
end

global record RiverResult2 
	points : {{number, number}}
	tangents : {{number, number}}
	widthTangents : {{number, number}}
	widths : {{number, number}}
	depths : {number}
	depthTangents : {number}
end

global record MapGenUtil
	findGoodRiverStartBounds : function(bounds : MapBounds) : RiverStartResult
	findGoodRiverStarts : function(bounds : MapBounds, startConfig : RiverStartConfig, attempts : integer) : {RiverStartResult}
	makeRivers : function(valleys : {RiverResult}, config : RiverBuilderConfig, startLength : number, startPosition : Vec2Serialized.Vec2, 
		startDirection : number, order? : integer, feederId? : integer, feederDir? : number, effluentIndex? : integer, i? : integer) : number
	makeRidges : function(RidgesConfig) : {RidgeResult}
	convertRiver : function(valleys : {RiverResult}) : {RiverResult2}
end

global record RiverMapGenUtil
	makeSubdivision : function(river : RiverResult, subdivideConfig : SubdivideConfig) : RiverResult
	makeLake : function(river : RiverResult, lakeConfig : LakeConfig, prepare? : boolean)
	makeCurve : function(river : RiverResult, curveConfig : CurveConfig)
	adjustFeeder : function(river : RiverResult, rivers : {RiverId : RiverResult}, _adjustConfig : AdjustFeederConfig) 
	subdivide : function(rivers : {RiverResult}, subdivideConfig : SubdivideConfig) 
	makeLakes : function(rivers : {RiverResult}, lakeConfig : LakeConfig) 
	makeCurves : function(rivers : {RiverResult}, curveConfig : CurveConfig) 
	adjustFeeders : function(rivers : {RiverResult}, adjustConfig : AdjustFeederConfig) 
end

global record CurveConfig
	baseStrength : number
	getCurviness : function(Vec2Serialized.Vec2) : number
	newRiver : boolean
	getWidthMultiplier : function(Vec2Serialized.Vec2) : number
end

global record AdjustFeederConfig

end

recordDef = false
