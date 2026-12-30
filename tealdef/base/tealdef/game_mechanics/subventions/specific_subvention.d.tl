recordDef = true

global record DeliverCargoSubventionParam is ISubvention.ISpecificSubventionParam
	target : Engine.Entity
end

global record DeliverCargoTownSubventionParam is ISubvention.ISpecificSubventionParam
	target : Engine.Entity
	cargoTypeId : CargoTypeId
end

global record DeliverPassengersSubventionParam is ISubvention.ISpecificSubventionParam
	target : Engine.Entity
	source : Engine.Entity
end

global record DeliverWorkersSubventionParam is ISubvention.ISpecificSubventionParam
	target : Engine.Entity
end

recordDef = false
