recordDef = true

global record SimPersonEow
	record SimPersonEowState
		happiness : number
		changeTendency : number
		isInCar : boolean
		
		destinationTargetIndex : integer
		moveMode : MoveMode
		destinationOriginIndex : integer
		lineId : Engine.Entity
		atBuilding : boolean
	end
	record SimPersonWidgetPluginParams is EowExtensionUtil.IEowWidgetsExtensionParams
		state : SimPersonEowState
	end

	SimPersonEowExtensionPoint : ExtensionPoint<SimPersonWidgetPluginParams>

	SimPersonLocationsPlugin : Recipe<SimPersonWidgetPluginParams>
	SimPersonHappinessPlugin : Recipe<SimPersonWidgetPluginParams>
	SimPersonRoutePlugin : Recipe<SimPersonWidgetPluginParams>
end

recordDef = false
