recordDef = true

global record MenuIconReactUtil
	record CardButtonParams
		bottomComponent : TreeNodeId
		onClick : function()
		onAttention : function(x : number, y : number)
		tooltip : string
		images : {string | Builtin.ImageViewParam}
		initialImageIndex : integer
		imageSwapOffsetSeconds : number
		displayDurationSeconds : number
		class : string
		extraChildren : {TreeNodeId}
		localKey : string
		enabled : boolean
		clipper : boolean
	end
	CardButton : Recipe<CardButtonParams>

	makeButton : function(
		text : string,
		onClick : function(),
		classes : string, 
		enabled? : boolean,
		tooltip? : string,
		ref? : ReactRefWrap,
		textColorClass? : string,
		buttonClass? : string
	) : TreeNodeId
	makeSecondaryButton : function(
		text : string,
		onClick : function(),
		classes? : string,
		enabled? : boolean,
		tooltip? : string,
		ref? : ReactRefWrap
	) : TreeNodeId
	makePrimaryButton : function(
		text : string,
		onClick : function(),
		classes? : string, 
		enabled? : boolean,
		tooltip? : string,
		ref? : ReactRefWrap
	) : TreeNodeId
	makeCardButton : function(
		text : string,
		onClick : function(),
		onAttention : function(x : number, y : number),
		tooltip : string, 
		images : {string | Builtin.ImageViewParam},
		initialImageIndex : integer,
		imageSwapOffsetSeconds? : number,
		displayDurationSeconds? : number,
		class? : string,
		extraChildren? : {TreeNodeId},
		enabled? : boolean
	) : TreeNodeId
	makeTabWidget : function(
		elements : {TreeNodeId},
		maxNumPerPage : integer,
		makeEmptyElem : (function(last : boolean) : TreeNodeId),
		numRows : integer,
		selectedTabState : ReactStateT<integer>,
		ref? : ReactRefWrap
	) : TreeNodeId
	makePage : function(
		commonParams : CommonMenuParams,
		text : string,
		back : function(),
		centerItem : TreeNodeId,
		extra : {TreeNodeId},
		campaignBriefingScreen? : boolean
	) : TreeNodeId

	makeCardLabelBottomComponent : function(
		textTitle : string,
		textDescription : string,
		textRight : string,
		postTitleChild : TreeNodeId,
		mainTitleCard : boolean
	) : TreeNodeId

	makeMainOuterCard : function(
		addSpacer : boolean,
		children : {TreeNodeId}
	) : TreeNodeId
	makeTabAnalogue : function(
		headerChildren : {TreeNodeId},
		bodyChildren : {TreeNodeId}
	) : TreeNodeId

	record HintWidgetParam
		record Data
			title : string
			description : string
			imagePath : string
		end

		tabId2Hints: {any : {Data}} -- integer|number|string
		selectedTab : any -- integer|number|string
		placeHolderHint : Data
	end
	record HintWidgetApi
		getHovered : function() : integer
		setHovered : function(index : integer)
	end
	HintWidget : RecipeWithApi<HintWidgetParam, HintWidgetApi>
	HintImage : RecipeWithApi<HintWidgetParam, HintWidgetApi>
end

recordDef = false
