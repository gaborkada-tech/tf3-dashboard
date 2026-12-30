recordDef = true

global record ButtonReactUtil
	makeTextButton : function(
		className : string,
		text : string,
		onClick : function(),
		tooltip : string,
		disabled? : boolean,
		textClass? : string,
		disableFocusableRecursive? : boolean
	) : TreeNodeId
	makeIconToggleButton : function(
		className : string,
		path : string,
		onClick : function(v : boolean),
		tooltip : string,
		enabled? : boolean,
		tag? : string,
		disableFocusableRecursive? : boolean,
		value? : boolean
	) : TreeNodeId
	makeIconButton : function(
		className : string,
		path : string,
		onClick : function(),
		tooltip : string,
		enabled? : boolean,
		tag? : string,
		disableFocusableRecursive? : boolean
	) : TreeNodeId
	makeIconTextButton : function(
		className : string,
		path : string,
		text : string,
		onClick : function(), 
		tooltip : string,
		enabled? : boolean,
		tag? : string,
		textClass? : string,
		disableFocusableRecursive? : boolean
	) : TreeNodeId
end

recordDef = false
