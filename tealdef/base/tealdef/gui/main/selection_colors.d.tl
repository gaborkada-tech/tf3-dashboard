recordDef = true

global record SelectionGuiConfig
	record ColorConfig
		selectionColor : GResColor
		selectionOutlineColor : GResColor
		selectionCircleColor : GResColor
		crosshairColor : GResColor
	end

	default : ColorConfig
	inverted : ColorConfig
	trafficLight : ColorConfig
end

recordDef = false
