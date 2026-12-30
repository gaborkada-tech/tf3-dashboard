recordDef = true

global record IndustriesWorkersState
	record IndustryState
		record Visitor
			time : integer
			entity : EntityUtil.EntityAndRevision
		end
		lastVisitors : {Visitor}
		pendingVisitors : {Visitor}
	end
	industriesState : {Engine.Entity : IndustryState}
end

recordDef = false
