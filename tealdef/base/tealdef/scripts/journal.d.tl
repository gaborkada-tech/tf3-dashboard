recordDef = true

global record JournalEntry
	new : function() : JournalEntry

	record Type
		LOAN : Type
		INTEREST : Type
		CONSTRUCTION : Type
		ACQUISITION : Type
		MAINTENANCE : Type
		INCOME : Type
		OTHER : Type
		SUBSIDY : Type
	end

	record Construction
		STREET : Construction
		TRACK  : Construction
		SIGNAL  : Construction
		STATION  : Construction
		DEPOT  : Construction
		BULLDOZER : Construction
		WAREHOUSE : Construction
		OTHER  : Construction
	end

	--- Journal entry Maintenance Category
	record Maintenance
		VEHICLE : Maintenance
		INFRASTRUCTURE : Maintenance
		OTHER : Maintenance
		VEHICLE_MAINTENANCE : Maintenance
	end

	--- Journal entry Other Category
	record Other
		OTHER : Other
	end

	record Carrier
		ROAD : Carrier
		RAIL : Carrier
		TRAM : Carrier
		OTHER : Carrier
		AIR : Carrier
		WATER : Carrier
	end

	--- Details about the classification of the journal entry
	record Category
		new : function() : Category

		--- The principal category
		type : Type
		--- The construction subcategory, only if type == Construction
		construction : Construction
		--- The maintenance subcategory, only if type == Maintenance
		maintenance : Maintenance
		--- The other subcategory, only if type == Other
		other : Other
		--- The carrier subcategory, only if type == Carrier
		carrier : Carrier
	end

	time : number
	amount : number
	category : Category
end

recordDef = false
