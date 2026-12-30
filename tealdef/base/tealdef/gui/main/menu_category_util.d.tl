recordDef = true

global record MenuCategoryUtil
	record FilterCategory
		category : string
		name : string
		order : number
		icon : string
	end

	filterCategoryLess : function(a : FilterCategory, b : FilterCategory) : boolean
	fetchMenuFilterCategories : function() : {string : FilterCategory}

	record CategoryFilterPanelParam
		categories : {MenuCategoryUtil.FilterCategory}
		updateSelection : function(index : integer, isSelected : boolean)
		selection : {boolean}
		isListEmpty : function() : boolean
		giveUpFocus : function()
	end
	CategoryFilterPanel : Recipe<CategoryFilterPanelParam>

	record FilterObject
		id : integer -- must be unique within a provided set!
		name : string
		iconPath : string
		availability : ModelMetadata.Availability
		menuCategory : ModelMetadata.MenuCategory
		speedLimit : number -- optional
		carriers : {Carrier} -- optional
		isAutoSelectable : boolean -- optional
	end

	record ObjectFilterBoxParam
		objectsSorted : {FilterObject}
		currentObjectId : integer
		onSelectionChange : function(selectedObjectId : integer)
		onFilterChange : function(filteredObjectIds : {integer})
		tooltip : string
	end
	ObjectFilterBox : Recipe<ObjectFilterBoxParam>

	record ObjectsCalloutButtonParam
		filterBoxParam : ObjectFilterBoxParam
		gameCtx : GameContext
	end
	FilterObjectsCalloutButton : Recipe<ObjectsCalloutButtonParam>

	enum ObjectType
		"Bridge"
		"Tunnel"
		"RailroadCrossing"
	end
	createNoObject : function(objectType : ObjectType) : FilterObject

	getIds : function(objects : {MenuCategoryUtil.FilterObject}) : {integer}

	--- get all objects based on rep which are available at the given year, sorted by the types inherent MenuCategory order
	--- @param rep repository
	--- @param year year in-game
	--- @param previousId optional id of the object which was previously selected, if it is available it will be included in the result regardless of the current year
	getAvailableObjectsSorted : function(rep : ResTypeRep<integer, table>, year : integer, previousId? : integer) : {FilterObject}
end

recordDef = false
