recordDef = true

global record HudGuiConfig
	record RenderDistances
		Town : number
		Industry : number
		Warehouse : number
		Depot : number
		Station : number
		Signal : number
		TransportVehicle : number
		DeadEndPath : number
		TownBuildingCargo : number
		Costs : number
	end
	renderDistances : RenderDistances

	record Colors
		FallbackVehicle : GResColor
		Perk : GResColor
		Capital : GResColor
	end
	colors : Colors

	vehicleIconOffsets : {string : {number}}
end

recordDef = false
