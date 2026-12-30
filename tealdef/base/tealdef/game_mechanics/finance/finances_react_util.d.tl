recordDef = true

global record FinancesReactUtil
	record FinancesChartParam
		chartData : ChartResult
		labels : {string}
		colors : {Vec4f}
		chartType : Builtin.SeriesParam.Type
		lineWidth : number
		xFormatter : (function(number) : string)
		yFormatter : (function(number) : string)
	end
	FinancesChart : Recipe<FinancesChartParam>

	record FinancesChartLegendParam
		chartData : ChartResult
		labels : {string}
		colors : {Vec4f}
	end
	FinancesChartLegend : Recipe<FinancesChartLegendParam>

	record FinancesCargoLegendParam
		chartData : ChartResult
		labels : {string}
		colors : {Vec4f}
		icons : {string}
		logNames : {string}
		yFormatter : function(number) : string
		setVisible : function(logName : string, show : boolean)
	end
	FinancesCargoLegend : Recipe<FinancesCargoLegendParam>

	record FinancesSliderParam
		value : integer
		min : integer
		max : integer
		onValueChange : (function(integer) : string)
		prefix : string
		postfix : string
	end
	FinancesSlider : Recipe<FinancesSliderParam>
end

recordDef = false
