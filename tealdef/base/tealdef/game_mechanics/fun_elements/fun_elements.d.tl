recordDef = true

global type BlimpUtil
global type UfoUtil

global record FunElementsState
	blimps : {BlimpUtil.BlimpData}
	ufos : {UfoUtil.UfoData}

	spawnNextUfoAtGameTime : number
end

global enum FunElementType
	"Blimp"
	"Ufo"
	"Cow"
end

global record FunElementsUtil
	externalGetFunElementsState: function() : FunElementsState
	getFunElementType: function(entity : Engine.Entity) : FunElementType
	funElementTypeToString: function(elementType : FunElementType) : string
end

recordDef = false
