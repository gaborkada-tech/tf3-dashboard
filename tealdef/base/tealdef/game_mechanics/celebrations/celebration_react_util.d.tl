recordDef = true

global enum CelebrationType 
	"ProductDeliveredToTown"
	"CargoDeliveredToIndustry"
	"PassengerTransportedInTown"
	"TownLevelUp"
	"CompanyLevelUp"
end

global record CelebrationAddedEventParams
	type : CelebrationType
	entity : EntityUtil.EntityAndRevision
	value : integer
	reputationEffect : boolean
	reputationEffectEntity : EntityUtil.EntityAndRevision
end

global record CelebrationsContainerParams
	gameCtx : GameContext
end

global record CelebrationReactUtil
	CelebrationsContainer : Recipe<CelebrationsContainerParams>
end

recordDef = false
