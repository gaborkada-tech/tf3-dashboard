recordDef = true

global record ViewManagerUtil
	baseNodeCanToggleDoubleSlipSwitch : function(Engine.Entity) : boolean

	baseNodeCanConfigTrafficLight : function(Engine.Entity) : boolean

	wouldCreateView : function(entity : Engine.Entity, componentFilter? : {Engine.ComponentType : boolean}, 
		withSoundEffect? : boolean) : Engine.Entity, {string}, boolean, Engine.Entity

	makeEntityReplaceAndComponentTypeFilter : function(componentTypes : {Engine.ComponentType}) : function(Engine.Entity) : boolean
end

recordDef = false
