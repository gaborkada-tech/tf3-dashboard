recordDef = true

global record EntityUtil
	record EntityAndRevision 
		entity : Engine.Entity
		revision : Engine.Revision
	end

	makeEntityAndRevision : function(Engine.Entity) : EntityAndRevision
	makeEntityAndRevision0 : function(Engine.Entity) : EntityAndRevision
	makeEntityAndRevision0Array : function({Engine.Entity}) : {EntityUtil.EntityAndRevision}
	entityEquals : function(EntityAndRevision, EntityAndRevision) : boolean
	entityChanged0 : function(EntityAndRevision) : boolean
	entityChanged : function(EntityAndRevision) : boolean
	getPosition : function(Engine.Entity) : Vec3f
	sameRevision : function(Engine.Revision, Engine.Revision) : boolean
	getEntityName : function(Engine.Entity) : string
	getPlayerOwned : function(Engine.Entity) : Engine.Component.PlayerOwned
	isOwnedByPlayer : function(Engine.Entity) : boolean
	isOwnedByPlayerOrNotOwned : function(Engine.Entity) : boolean

	getBoundingVolumePosition : function(Engine.Component.BoundingVolume) : Vec3f
end

recordDef = false
