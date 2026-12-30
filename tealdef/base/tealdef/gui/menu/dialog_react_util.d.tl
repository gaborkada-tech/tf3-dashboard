recordDef = true

global record DialogReactUtil
	record DialogWindowParam
		enum Mode
			"Flow"
			"Box"
		end
		record Choice
			text : string
			tooltip : string
			onClick : function()
			isSecondary : boolean -- nil/false by default
			enabled : boolean -- nil/false by default
		end
		onClose : function()
		closable : boolean
		setBlockedForModal : function(blocked : boolean)
		windowTitle : string
		displayText : string
		x : number
		y : number
		choices : {Choice}
		onBackChoiceIndex : integer -- specifies which choice has to be choosen at on back, default does NOTHING (to avoid bad side effects)
		mode : Mode
		windowClass : string
		windowId : string
		closeOnPressOutside : boolean -- nil/true by default
	end
	DialogWindow : Recipe<DialogWindowParam>
end

recordDef = false
