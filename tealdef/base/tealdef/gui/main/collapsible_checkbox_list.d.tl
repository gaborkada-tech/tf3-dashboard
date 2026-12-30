recordDef = true

global record CheckboxList
	record CollapsibleCheckboxListParam
		onToggle : function(index : integer)
		isToggled : function(index : integer) : boolean

		header: string
		makeEntries : function() : {{TreeNodeId, integer}} -- second param is for level (defaults to 1 if nil)
		hasArrow : boolean -- defaults to false if nil
		verticalScrollPolicy : Builtin.Type.ScrollBarPolicy -- defaults to AlwaysOff if nil
	end
	CollapsibleCheckboxList : Recipe<CollapsibleCheckboxListParam>

	record CheckboxListCalloutParam
		calloutContainerRef : ReactRefWrapApi0<CalloutApi>

		onToggle : function(index : integer)
		isToggledDependentSource : ReactStateT<any>
		transformDependentSourceFn : function({integer}, any) : {integer}

		header: string
		makeEntries : function() : {{TreeNodeId, integer}} -- second param is for level (defaults to 1 if nil)
		hasArrow : boolean -- defaults to false if nil
		verticalScrollPolicy : Builtin.Type.ScrollBarPolicy -- defaults to AlwaysOff if nil
		indeterminateToggleToChecked : boolean -- if true, toggling an indifferent checkbox will set it to checked instead of unchecked

		tooltip : string
	end
	CheckboxListCallout : Recipe<CheckboxListCalloutParam>
end

recordDef = false
