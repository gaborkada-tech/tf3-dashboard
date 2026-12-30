recordDef = true

global record CalloutReactUtil
	record ToggleCalloutButtonParamsT<R is IRecipeParamWithMeta>
		gameCtx : GameContext
		button : TreeNodeId
		toggleButtonClass : string

		calloutContainerRef :  ReactRefWrapApi0<CalloutApi>
		recipe : Recipe<R>
		recipeParam : R

		anchor : Vec2f
		gravity : Vec2f
		
		getPositionFn : function() : Vec2f --overrides automatic placement
		recipeParamCompareFn : function(R, R) : boolean -- overrides default compare

		onOpenedChanged : function(boolean)

		onValueChange : function(integer)

		tooltip : string
	end
	record ToggleCalloutButtonApi
		close : function()
	end
	ToggleCalloutButton : Recipe<ToggleCalloutButtonParamsT<IRecipeParamWithMeta>>

	record DefaultCalloutWrapperParamsT<R is IRecipeParamWithMeta> is IRecipeParamWithMeta
		recipe : Recipe<R>
		recipeParam : R
	end
	DefaultCalloutWrapper : Recipe<DefaultCalloutWrapperParamsT<IRecipeParamWithMeta>>
end

recordDef = false
