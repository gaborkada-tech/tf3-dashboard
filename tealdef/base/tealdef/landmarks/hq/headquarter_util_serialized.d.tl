recordDef = true

global record HeadquarterUtilSerialized
	record SlotData
		id : integer
		height : number
		size : Vec2Serialized.Vec2
	end

	record SlotSetup
		slotType : string
		offset : Vec2Serialized.Vec2
		orientation : integer
		skipOrientation : boolean
		heightOffset : number
		perimeter : boolean
		cellSize : {Vec2Serialized.Vec2}
		shift : Vec2Serialized.Vec2
		variant : integer
	end

	record HeadquarterConnector
		slotTypes : {string}
		group : string
		offset : Vec2iSerialized.Vec2i
	end

	record HeadquarterModuleMetadata
		cellSize : {Vec2Serialized.Vec2}
		fenceCellSize : {Vec2Serialized.Vec2}
		fenceEntrance : boolean
		slots : {SlotSetup}
		size : Vec2iSerialized.Vec2i
		connectors : {string : {HeadquarterConnector}}
		canRotate : boolean
	end

	record HeadquarterConstructionResult is ConstructionUtilSerialized.IConstructionResult
		slotIds : {integer : integer}
		cells : {number : {number : integer}}
		runLaterFns : {function()}

		encodeSlotId : function(coord : Vec2Serialized.Vec2, slotType : string, orientation : integer) : integer
		decodeSlotId : function(slotId : integer) : Vec2Serialized.Vec2, string, integer, integer
		isOccupied : function(coord : Vec2Serialized.Vec2) : integer
		markOccupied : function(coord : Vec2Serialized.Vec2, slotId : integer)
		addSlot : function(coord : Vec2Serialized.Vec2, type : string, sizex : integer, sizey : integer,
		slotHeight : number, orientation : integer, heightOffset? : Vec3Serialized.Vec3, variant? : integer)
		occupySlot : function(cellSize : {Vec2Serialized.Vec2}, fenceCellSize : {Vec2Serialized.Vec2}, coord : Vec2Serialized.Vec2, orientation : integer, slotId : integer)
		makeSlots : function(cellSize : {SlotSetup}, cellSize : {Vec2Serialized.Vec2}, coord : Vec2Serialized.Vec2, orientation : integer, variant? : integer)

		addAlignmentColliderAndGroundTexture : function(cellSize : {Vec2Serialized.Vec2}, fenceCellSize : {Vec2Serialized.Vec2}, transf2 : Mat4Serialized.Mat4)
		addFence : function(cellSize : {Vec2Serialized.Vec2}, fenceCellSize : {Vec2Serialized.Vec2}, coord : Vec2Serialized.Vec2, tag : string, transf2 : Mat4Serialized.Mat4, orientation : integer, skipFront : boolean)

		rotate : function(coord : Vec2Serialized.Vec2, orientation : integer) : Vec2Serialized.Vec2

		runLater : function(function())
	end
end

recordDef = false
