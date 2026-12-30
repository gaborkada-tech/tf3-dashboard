recordDef = true

global record TileListReactUtil
	record TileListParams
		elements : {TreeNodeId}
		numCols : integer
		numRows : integer
	end
	TileList : Recipe<TileListParams>

	record TileElementParams
		record InfoIconParams
			path : string
			label : string
			tooltip : string
			iconTooltip : string
			labelTooltip : string
			secondary : boolean

			--- true ==> ERROR, false ==> WARNING, nil ==> no problem
			critical : boolean
		end

		title : string
		tileTooltip : string
		infoIcons : {InfoIconParams}
		detailsAsPrimaryButton : boolean

		onClickMain : function() -- optional
		onClickDetails : function() -- optional
		onDoubleClickMain : function() -- optional
		
		createImage : function() : TreeNodeId
		createButtons : function() : {TreeNodeId}, function()
		calloutContainerRef : ReactRefWrapApi0<CalloutApi>
	end
	
	TileElement : Recipe<TileElementParams>
end

recordDef = false
