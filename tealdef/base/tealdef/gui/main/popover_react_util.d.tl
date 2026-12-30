recordDef = true

global record PopoverReactUtil
	record PopoverWindowParam
		onClose : function
		windowClass : string
		windowTitle : string
		x : number
		y : number
		recipe : IRecipe
		params : any
		compact : boolean
		inputActionBubbleUpFilter : Builtin.Type.InputActionBubbleUpFilter
	end

	record TogglePopoverButtonParams
		gameCtx : GameContext
		getPositionFn : function() : Vec2f
		tooltip : string
		icon : string
		extraButtonClass : string
		recipe : IRecipe
		params : any
		compact : boolean
		windowClass : string
	end

	PopoverWindowContent : Recipe<PopoverWindowParam>
	PopoverWindow : Recipe<PopoverWindowParam>
	TogglePopoverButton : Recipe<TogglePopoverButtonParams>

end

recordDef = false
