recordDef = true

global record CreditsReactUtil

	record CreditsContentParam
		setPause : function(value : boolean)
		getPause : function() : boolean
		setFinished : function()
		stopOnBreakpoint : boolean
	end

	record Credit
		filterOut : any
		type : string
		text : string
		rich : boolean
		image : string
		subItems : {{Credit}}
	end

	record Slide
		enum SlideType
			"SingleColumn"
			"TwoColumns"
			"Scroller"
			"Breakpoint"
		end
		slideType : SlideType
		items : {Credit}
		rows : {{{Credit}}}
		duration : number
	end

	slides : {Slide}

	CreditsContent : Recipe<CreditsContentParam>
end

recordDef = false
