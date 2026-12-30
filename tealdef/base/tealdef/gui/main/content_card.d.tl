recordDef = true

global record ContentCard
	record CalloutWrapperParam is IRecipeParamWithMeta
		recipeAndParam : ContentCard.RecipeAndParamErased
		extraChildren : {TreeNodeId} -- Note: only use these for elements that are always visible
		separatorBetweenExtraChildren : boolean
		calloutText : string
		gameCtx : GameContext
		showOnRightSide : boolean
		isPermanent : boolean
		isCollapsibleButton : boolean
		hovering : boolean
	end

	InfoCalloutWrapper : Recipe<CalloutWrapperParam>



	record RecipeAndParamErased
		recipe : Recipe<any>
		param : any
	end

	record ContentCardParam
		title : string
		titleOnHoverFocus : function(isSelected : boolean)

		initialCalloutTextPermanent : string
		recipeAndParamPermanent : RecipeAndParamErased
		extraChildrenPermanent : {TreeNodeId}
		separatorBetweenExtraChildren : boolean
		hasPermanentFocusables : boolean

		initialCalloutTextCollapsible : string
		recipeAndParamCollapsible : RecipeAndParamErased
		-- Note: collapsible elements should not get extraChildren

		setCollapsibleExpanded : function(boolean)
		collapsibleExpanded : boolean

		gameCtx : GameContext
		showOnRightSide : boolean
	end

	record ContentCardApi
		setPermanentCalloutText : function(string)
		setCollapsibleCalloutText : function(string)
	end

	ContentCard : RecipeWithApi<ContentCardParam, ContentCardApi>

	makeRecipeAndParam: function<T>(recipe : Recipe<T>, param : T) : RecipeAndParamErased
	makeRecipe0: function(recipe : Recipe0) : RecipeAndParamErased
	makeContentCardsCollapsibleFunctions : function(collapsibleCardsState : ReactStateT<{string : boolean}>, onlyOneExpandable : boolean) : function(string, boolean), function(string)
	useShowCalloutOnRight : function(refWindow : ReactRefWrap) : boolean

	makeInfoHint : function(hint : string, addIcon : boolean) : TreeNodeId
end

recordDef = false
