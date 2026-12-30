recordDef = true

global record FinanceToolParam is ToolReactUtil.IToolParam
	enum TabKey
		"Overview"
		"Finances"
		"Assets"
		"Loans"
		"CargoLifetime"
	end

	initialTabKey : TabKey
	isMoneyEditable : boolean
end

recordDef = false
