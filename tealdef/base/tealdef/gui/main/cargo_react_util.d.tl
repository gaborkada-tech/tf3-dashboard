recordDef = true

global record CargoReactUtil
	record VehicleCargoInfoParams
		vehicleEntity : Engine.Entity
		showEmpty : boolean -- show with number 0 if empty
		showLoadingIndicator : boolean
		mode : GuiReactUtil.LabelMode
		cargoTypeFilter : function(CargoTypeId) : boolean

		getEmptyItem : function() : TreeNodeId -- use special recipe if empty
	end
	record LineCargoInfoParams
		lineEntity : Engine.Entity
		makeEmptyItem : TreeNodeId
		mode : GuiReactUtil.LabelMode
	end
	record WarehouseCargoInfoParams
		warehouseEntity : Engine.Entity
		makeEmptyItem : TreeNodeId
		showTendency : boolean
		mode : GuiReactUtil.LabelMode
	end

	makeVehicleCargoInfo : function(VehicleCargoInfoParams) : TreeNodeId
	LineCargoInfo : Recipe<LineCargoInfoParams>
	WarehouseCargoInfo : Recipe<WarehouseCargoInfoParams>

	makeIcon : function(class : string, icon : string, tooltip : string, forceFocusable? : boolean) : TreeNodeId
	makeCargoIcon : function(CargoTypeId, ?string, ?string, withoutTooltip? : boolean, forceFocusable? : boolean, tooltipModifier? : function(string) : string) : TreeNodeId
	makeCargoClassIcon : function(CargoTypeId, ?string) : TreeNodeId

	makeTooltipStockCompatibility : function(Engine.Component.TransportVehicle.LoadSpeedModifiers) : string
	makeTooltipVehicleCompatibility : function(Engine.Component.TransportVehicle.LoadSpeedModifiers) : string

	record CargoIconLabelIndicatorParams
		cargoType : CargoTypeId
		cargoTypes : {CargoTypeId}
		iconStyle : string
		label : string
		richLabel : GuiReactUtil.RichLabel
		labelFontColor : GuiReactUtil.LabelFontColor
		labelMode : GuiReactUtil.LabelMode
		labelTooltip : string
		indicatorIconPath : string
		iconOverride : string
		loadingIndicator : TreeNodeId
		shippingState : GuiReactUtil.ShippingState
	end
	makeCargoIconLabelIndicator : function(CargoIconLabelIndicatorParams) : TreeNodeId

	record CargoListParams
		gameCtx : GameContext
		cargoTypeLoadSpeed : {{CargoTypeId, number}}
		allCargo : boolean
	end
	CargoList : Recipe<CargoListParams>

	record LocationCargoListParams
		enum LocationCargoListLayout
			"VERTICAL"
			"HORIZONTAL"
			"FLOW"
		end

		locationParams : CargoUtil.CargoLocationParams
		cargoTypeFilter : function(CargoTypeId) : boolean
		layout : LocationCargoListLayout
		sortOrder : CargoUtil.CargoListSortOrder
		groupIfAllEmpty : boolean
		getCargoItemLayout : function(CargoUtil.CargoTypeInfo, GuiReactUtil.ShippingState) : TreeNodeId
		getFrownyIconLayout : function(summary : UtilCargo.CargoQualityData, cargoIsPassengers : boolean, shippingState : GuiReactUtil.ShippingState) : TreeNodeId
		getEmptyItem : function() : TreeNodeId
		shippingState : GuiReactUtil.ShippingState
	end

	LocationCargoList : Recipe<LocationCargoListParams>

	record CargoInputOutputData
		record CargoData 
			count : integer
			max : integer
			cargoType : CargoTypeId
			allCargoType : boolean
		end
		inputs : {CargoData}
		outputs : {CargoData}
	end

	record CargoInputOutputParams
		data : CargoInputOutputData
		inputDistrict : LandUseType -- optional, default is nil
		outputDistrict : LandUseType -- optional, default is nil
		showPercentage : boolean
	end
	CargoInputOutputIndicator : Recipe<CargoInputOutputParams>
	CargoIconLabelIndicator : Recipe<CargoIconLabelIndicatorParams>

	makeCargoInputOutputDataForStorage : function(entity : Engine.Entity) : CargoReactUtil.CargoInputOutputData
	makeCargoInputOutputDataForStocklist : function(entity : Engine.Entity, inputCount : boolean, inputMax : boolean, 
		outputCount : boolean, outputMax : boolean) : CargoInputOutputData
	makeCargoInputOutputDataForConstructionData : function(entity : Engine.Entity) : CargoInputOutputData

	record CargoSpecializationParams
		cargoClasses : {string}
		horizontalLayout : boolean
	end

	CargoClassSpecialization: Recipe<CargoSpecializationParams>
end

recordDef = false
