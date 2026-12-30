recordDef = true

global record RuleDurationInfoParams
	durationText : string
	boosted : boolean
	slowdown : boolean
end

global record IndustryWindowRuleDurationParams
	entity : Engine.Entity
	ruleNumber : integer
end

global record RuleProgressBarParams
	entity : Engine.Entity
	ruleNumber : integer
	durationAsTooltip : boolean
	invertProgressBar : boolean
end

global record RuleInputOutputWidgetParams
	entity : Engine.Entity
	ruleNumber : integer
	isInput : boolean
	recipe : Recipe<IndustryUtil.RuleInputOutputCargoParams>
	isIndustry : boolean
	onlyOneProductionLine : boolean
end

global record RuleWidgetParams
	entity : Engine.Entity
	ruleNumber : integer
	durationAsTooltip : boolean
	invertProgressBar : boolean
	isBoosted : boolean
	isIndustry : boolean
end

global record RuleProgressBarParams
	entity : Engine.Entity
	ruleNumber : integer
	durationAsTooltip : boolean
	invertProgressBar : boolean
end

global record ProductionRulesWidgetParams
	entity : Engine.Entity
	isIndustry : boolean
	maxLevel : boolean
	failedToExpand : boolean
end

global record IconAndLabelParams
	icon : string
	iconTooltip : string
	count : string
	countTooltip : string
	annualCount : string -- optional
	annualCountTooltip : string -- optional
end

global record ProductionIconWithBubbleParams
	icon : string
	iconTooltip : string
	count : string
	countTooltip : string
end

global record WorkplacesBoosterParams
	entity : Engine.Entity
	boosted : boolean
end

global record WorkplacesBoosterMinimumIconParams
	entity : Engine.Entity
end

global record WorkplacesBoosterProgressBarParams
	entity : Engine.Entity
end

global record WorkplacesBoostFactorIconParams
	entity : Engine.Entity
end

global record IndustryReactUtil
	makeIconAndLabel : function(icon : string, iconTooltip : string, count: string, countTooltip: string) : {TreeNodeId}
	isPersonCapacityBoosted : function(entity : Engine.Entity) : boolean

	GetRuleDurationTextAndBoosted : function(entity : Engine.Entity, ruleNumber : integer, showDecayFactor? : boolean) : RuleDurationInfoParams


	IndustryWindowRuleDurationWidget : Recipe<IndustryWindowRuleDurationParams>
	RuleProgressBar : Recipe<RuleProgressBarParams>
	IndustryWindowRuleInputOutputWidget : Recipe<RuleInputOutputWidgetParams>
	ProductionRuleWidget : Recipe<RuleWidgetParams>
	ProductionRulesWidget : Recipe<ProductionRulesWidgetParams>
	ProductionIconWithBubble : Recipe<ProductionIconWithBubbleParams>
	IconAndLabelWidget : Recipe<IconAndLabelParams>
	WorkplacesBoosterRow : Recipe<WorkplacesBoosterParams>
end

recordDef = false
