recordDef = true

global record ArrivalTracker

	record FilterData
		to : integer
		from : integer
		cargotype : string
	end

	record TrackerState
		record Filters
			cargo : { string : boolean }
			person : { string : boolean }
		end
		filterdata : { string : FilterData }
		data : { string : integer }
		filters : Filters
	end

	initStateIfEmpty : function(trackerState : TrackerState) : TrackerState
	track : function(filtername : string, options? : ArrivalTracker.FilterData)
	get : function(filtertname : string) : integer

end

recordDef = false
