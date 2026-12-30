recordDef = true

global record NotificationColors
	Caution : GResColor
	Problem : GResColor
	Info : GResColor
	Achievement : GResColor
	Unkown : GResColor

	record OpportunityColor
		Active : GResColor
		Complete : GResColor
		Missed : GResColor
		Proposed : GResColor
		Failed : GResColor
	end
	Opportunity : OpportunityColor
end

recordDef = false
