recordDef = true

global record TownReactUtil
	getRatingClass : function(RatingLevel) : string
	getStringForTownAuthorityEventFactors : function(TownAuthorityEventFactors.EventType) : string
	getAdviceForTownAuthorityEventFactors : function(TownAuthorityEventFactors.EventType, integer) : string

	enum TownInfoTabType
		"Overview"
		"Reputation"
		"Bonuses"
		"Supplies"
		"Traffic"
		"Happiness"
		"Delivery"
		"Noise"
		"Pollution"
	end

	record RatingBarParams
		icon : string
		tooltip : string
		barTooltip : string
		value : number
		maxValue : number
		numFractions : integer
		onClick : function()
		hideText : boolean
		showIcon : boolean
	end
	RatingBar : Recipe<RatingBarParams>
	record TownDetailsParam
		entity : Engine.Entity
		setLinesExpandedState : function(ratingKey : string, value : boolean)
	end
	getEditorSupplyDetails : function() : Recipe<TownReactUtil.TownDetailsParam>
	GetRatingsDashboard : function() : {TownInfoTabType : {TownUtil.Rating, Recipe<TownDetailsParam>, string}}
	
	record TownRatingIconWithTextParams
		entity : Engine.Entity
		rating : TownUtil.Rating
		text : string
		tooltip : string
		wideIcon : boolean
		activeTab : boolean
	end
	TownRatingIconWithText : Recipe<TownRatingIconWithTextParams>

	getGrowthLevelText : function(growthLevel : RatingLevel) : string

	TownPopulationWidget : Recipe<TownDetailsParam>

	record TownRatingIconParams
		enum IconSize
			"Default"
			"Large"
		end
		entity : Engine.Entity
		rating : TownUtil.Rating
		tooltip : string
		iconSize : IconSize
	end

	TownRatingIcon : Recipe<TownRatingIconParams>
end

recordDef = false
