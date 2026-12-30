recordDef = true

global record FinancesUtil
	getCarrierLabel : function(JournalEntry.Carrier) : string
	getOtherLabel : function(JournalEntry.Other) : string
	getKeyLabel : function({JournalEntry.Type, JournalEntry.Maintenance, JournalEntry.Construction}) : string
	scaleWithInflation : function(number) : integer
	getKeyGroupOrder : function({JournalEntry.Type, JournalEntry.Maintenance, JournalEntry.Construction}) : integer
end

recordDef = false
