recordDef = true

global record GameplayColors
	IndustryBoost : GResColor
	TownGrowth : GResColor
	Maintenance : GResColor

	record SatisfactionColors
		Happy : GResColor
		Aloof : GResColor
		Sad : GResColor
	end
	Satisfaction : SatisfactionColors

	record ShippingStateColors
		Warehouse : GResColor
		WaitingPassenger : GResColor
		Vehicle : GResColor
		IndustryInput : GResColor
		IndustryOutput : GResColor
	end
	ShippingState : ShippingStateColors
end

recordDef = false
