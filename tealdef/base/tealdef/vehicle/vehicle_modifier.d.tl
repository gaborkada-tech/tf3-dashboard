recordDef = true

global record VehicleModifierChanger
	enum Modification
		"TopSpeed"
		"Noise"
		"Pollution"
		"Comfort"
	end
	entity : Engine.Entity
	modifications : { Modification : number }
	id : string
end

global record VehicleModifierState
	modificationMap : { Engine.Entity : { string : { VehicleModifierChanger.Modification : number } } }
end

recordDef = false
