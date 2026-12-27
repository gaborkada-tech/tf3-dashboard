recordDef = true


global record CargoFilterUtil
	record CargoFilterParams
		lineEntity : Engine.Entity
		stopNumber : integer
		pos : Vec2f
		stopIndex : integer -- zero-based
		onClose : function()

		gameCtx : GameContext
		action : function() : TreeNodeId
	end

	 CargoFilterWindow : Recipe<CargoFilterParams>
end

recordDef = false
